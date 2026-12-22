// dom-tools.js
// Source: extracted from inline JS in BrowserToolProvider.swift (DOM tools)
// Injected as: WKUserScript @ atDocumentStart, forMainFrameOnly: false
//
// These functions are invoked by Swift via `callAsyncJavaScript(_:arguments:)`,
// which passes parameters as native typed values — NO string interpolation,
// NO escaping. Selectors and values arrive as real JS strings, so there is
// no injection surface. The functions live on the page's window so
// `contentWorld: .page` calls can reach them.
//
// Each function returns a short status string matching the old `eval` shape,
// so BrowserToolProvider's return values stay unchanged.
//
// Element resolution accepts THREE targeting modes (checked in this order):
//   ref      — a `data-desire-ref` id from the last getPageSnapshot
//   text     — visible text / aria-label / title, score-matched (e.g. "点赞")
//   selector — a plain CSS selector
// Whatever resolves is then walked UP to the nearest actually-clickable
// ancestor: modern frameworks put handlers on a <div> wrapper, and SVG
// children have no `.click()` at all.

// --- Element resolution helpers ---

// Is `node` something a real user could activate?
function __desireIsClickable(node) {
    if (!node || node.nodeType !== 1) return false;
    var tag = node.tagName.toLowerCase();
    if (tag === "button" || tag === "a" || tag === "summary" ||
        tag === "select" || tag === "label" || tag === "option") return true;
    if (tag === "input" && node.type !== "hidden") return true;
    if (tag === "textarea" || node.isContentEditable) return true;
    var role = node.getAttribute("role");
    if (role === "button" || role === "tab" || role === "menuitem" ||
        role === "checkbox" || role === "radio" || role === "option" ||
        role === "switch" || role === "link") return true;
    if (node.hasAttribute("onclick")) return true;
    if (node.hasAttribute("tabindex") && node.getAttribute("tabindex") !== "-1") return true;
    try {
        if (window.getComputedStyle(node).cursor === "pointer") return true;
    } catch (err) {}
    return false;
}

// Walk up (max 6 hops) from a child hit (svg path, icon span, inner text)
// to the element that will actually respond to activation.
function __desireClickableAncestor(el) {
    var node = el;
    for (var hops = 0; node && node !== document.body && hops < 6; hops++) {
        if (__desireIsClickable(node)) return node;
        node = node.parentElement;
    }
    return el;
}

// Score-based lookup by visible text. Handles icon buttons whose only
// labels are aria-label/title, and framework nodes with plain innerText.
function __desireFindByText(text) {
    var q = String(text).trim().toLowerCase();
    if (!q) return null;
    var candidates = __desireDeepQSA(
        "button, a, [role], [onclick], label, summary, input, textarea, " +
        "svg, span, div, li, td, p, h1, h2, h3, h4, h5, h6");
    var best = null, bestScore = -Infinity;
    for (var i = 0; i < candidates.length; i++) {
        var el = candidates[i];
        var rect = el.getBoundingClientRect();
        if (rect.width < 2 || rect.height < 2) continue;
        var style = window.getComputedStyle(el);
        if (style.visibility === "hidden" || style.display === "none") continue;
        var label = (el.getAttribute("aria-label") || el.innerText ||
                     el.getAttribute("title") || "")
                    .trim().toLowerCase();
        if (!label || label.length > 300) continue;
        var score = -1;
        if (label === q) score = 100;
        else if (label.indexOf(q) === 0) score = 80;
        else if (label.indexOf(q) !== -1) score = 50;
        else if (q.length >= 4 && label.indexOf(q.substring(0, 4)) !== -1) score = 20;
        if (score <= 0) continue;
        // Prefer deeper (more specific) nodes, native controls, tight labels.
        var depth = 0, n = el;
        while (n && n !== document.body) { depth++; n = n.parentElement; }
        var native = __desireIsClickable(el) ? 8 : 0;
        score += Math.min(depth, 30) * 0.5 + native - Math.abs(label.length - q.length) * 0.05;
        if (score > bestScore) { bestScore = score; best = el; }
    }
    return best;
}

async function __desireResolveEl(selector, ref, text) {
    var el = null;
    if (ref) {
        var refStr = String(ref);
        var rm = refStr.match(/^([ef]\d+)@(g\d+)$/);
        if (!rm) throw new Error('stale-ref (legacy-ref) — call getPageSnapshot again');
        if (!window.__desireRefGeneration || window.__desireRefGeneration !== rm[2]) {
            throw new Error('stale-ref (' + (window.__desireRefInvalidReason || 'generation-replaced') + ') — call getPageSnapshot again');
        }
        var safeRef = refStr.replace(/\\/g, '\\\\').replace(/"/g, '\\"');
        el = document.querySelector('[data-desire-ref="' + safeRef + '"]');
        if (!el) {
            var refHits = __desireDeepQSA('[data-desire-ref="' + safeRef + '"]');
            el = refHits.length ? refHits[0] : null;
        }
        if (!el) throw new Error('stale-ref (missing-ref) — call getPageSnapshot again');
    } else if (text) {
        el = __desireFindByText(text);
    } else if (selector) {
        // 快路径：主文档 → 同源 iframe；仍没有就深穿透（shadow DOM）。
        el = document.querySelector(selector);
        if (!el) {
            var docs = __desireAllDocs();
            for (var di = 1; di < docs.length && !el; di++) {
                try { el = docs[di].querySelector(selector); } catch (err) {}
            }
        }
        if (!el) {
            var deepHits = __desireDeepQSA(selector);
            el = deepHits.length ? deepHits[0] : null;
        }
    }
    if (!el) return null;
    return __desireClickableAncestor(el);
}

// v0.9.50 F-22: generation-bound refs. Invalidate all snapshot refs in this world.
function __desireInvalidateRefs(cause) {
    window.__desireRefGeneration = null;
    window.__desireRefInvalidReason = cause || 'invalidated';
    var stale = __desireDeepQSA("[data-desire-ref]");
    for (var s = 0; s < stale.length; s++) {
        try { stale[s].removeAttribute("data-desire-ref"); } catch (err0) {}
    }
    return true;
}

function __desireInsideRoot(root, el) {
    var n = el;
    while (n) {
        if (n === root) return true;
        if (n.parentNode) n = n.parentNode;
        else if (n.host) n = n.host;
        else break;
    }
    return false;
}

function __desireStableLocator(el) {
    try {
        if (!el || !el.getRootNode || el.getRootNode() !== document) return '';
        function esc(v) {
            return (window.CSS && CSS.escape) ? CSS.escape(String(v))
                : String(v).replace(/["\\]/g, '\\$&');
        }
        var tag = el.tagName ? el.tagName.toLowerCase() : '';
        var cands = [];
        if (el.id) cands.push('#' + esc(el.id));
        var dt = el.getAttribute('data-testid');
        if (dt) cands.push('[data-testid="' + esc(dt) + '"]');
        var dt2 = el.getAttribute('data-test-id');
        if (dt2) cands.push('[data-test-id="' + esc(dt2) + '"]');
        var name = el.getAttribute('name');
        if (name && tag) cands.push(tag + '[name="' + esc(name) + '"]');
        var aria = el.getAttribute('aria-label');
        if (aria && tag) cands.push(tag + '[aria-label="' + esc(aria) + '"]');
        for (var i = 0; i < cands.length; i++) {
            if (cands[i].length > 120) continue;
            try {
                if (document.querySelectorAll(cands[i]).length === 1) return cands[i];
            } catch (err) {}
        }
    } catch (err) {}
    return '';
}

// --- DOM mutation (side-effect tier) ---

// Resolves the target (selector/ref/text), scrolls it into the viewport
// (instant, so the rect is valid immediately), and returns its bounding
// rect as a JSON string — consumed by the trusted-input click/hover path
// in SyntheticInput.swift. Returns "" when nothing resolves.
async function __desireElementRect({selector, ref, text}) {
    var el = await __desireResolveEl(selector, ref, text);
    if (!el) return "";
    el.scrollIntoView({ block: "center", inline: "center", behavior: "instant" });
    var r = __desirePageRect(el);
    return JSON.stringify({ x: r.left, y: r.top, w: r.width, h: r.height });
}

// In-page click fallback: full pointer+mouse sequence with coordinates, so
// delegated listeners (React/Vue root handlers, jQuery) see a realistic
// activation — a bare `.click()` misses pointerdown/mousedown consumers.
// dblclick 探针与合成兜底（v0.8.53 回归）：darwin 27 上 NSApp.sendEvent 的
// clickCount=2 trusted 序列实测不再被 WebKit 合成 dblclick（E2E 两次实证，
// 工具却照报成功）。先装 document 级探针，trusted 序列发完后读计数；没触发
// 就按目标元素补发合成 dblclick（detail=2、bubbles），并如实回报。
async function __desireDblProbeInstall() {
    window.__desireDblHits = 0;
    window.__desireDblHandler = function () { window.__desireDblHits++; };
    document.addEventListener("dblclick", window.__desireDblHandler, true);
    return "installed";
}
async function __desireDblProbeCount() {
    var hits = window.__desireDblHits || 0;
    if (window.__desireDblHandler) {
        document.removeEventListener("dblclick", window.__desireDblHandler, true);
        window.__desireDblHandler = null;
    }
    return String(hits);
}
async function __desireDblSynthesize({selector, ref, text}) {
    var el = await __desireResolveEl(selector, ref, text);
    if (!el) return "target not found";
    var r = el.getBoundingClientRect();
    var opts = {
        bubbles: true, cancelable: true, view: window, detail: 2,
        clientX: r.left + r.width / 2, clientY: r.top + r.height / 2
    };
    el.dispatchEvent(new MouseEvent("dblclick", opts));
    return "synthesized dblclick on " + (el.tagName || "?");
}

async function __desireClick({selector, ref, text}) {
    var el = await __desireResolveEl(selector, ref, text);
    if (!el) {
        var which = text ? ("text '" + text + "'") : (ref ? ("ref " + ref) : selector);
        return "Element not found: " + which;
    }
    el.scrollIntoView({ block: "center", behavior: "instant" });
    var r = el.getBoundingClientRect();
    var opts = {
        bubbles: true, cancelable: true, view: window, button: 0,
        clientX: r.left + r.width / 2, clientY: r.top + r.height / 2
    };
    try {
        el.dispatchEvent(new PointerEvent("pointerover", opts));
        el.dispatchEvent(new MouseEvent("mouseover", opts));
        el.dispatchEvent(new PointerEvent("pointerdown", opts));
        el.dispatchEvent(new MouseEvent("mousedown", opts));
        if (el.focus) el.focus();
        el.dispatchEvent(new PointerEvent("pointerup", opts));
        el.dispatchEvent(new MouseEvent("mouseup", opts));
        el.dispatchEvent(new MouseEvent("click", opts));
    } catch (err) {
        if (el.click) el.click();
    }
    return "Clicked";
}

async function __desireFill({selector, value, ref}) {
    var el = await __desireResolveEl(selector, ref, null);
    if (!el) return "Element not found";
    // 页面编辑 journal（v0.9.19 ③-1）：fill 也可撤。
    var journal = typeof __desirePageEditBegin === "function";
    if (journal) { __desirePageEditBegin(); __desirePageEditRecordElement(el); }
    // React/Vue-controlled inputs ignore plain `el.value = ...`: the
    // framework installs its own value property over the element and only
    // reacts when the ORIGINAL prototype setter wrote the change. Write
    // through the prototype descriptor, then fire the same event sequence
    // a real keystroke produces.
    var proto = el instanceof HTMLTextAreaElement
        ? HTMLTextAreaElement.prototype
        : HTMLInputElement.prototype;
    var desc = Object.getOwnPropertyDescriptor(proto, "value");
    function set(v) {
        if (desc && desc.set) { desc.set.call(el, v); } else { el.value = v; }
        el.dispatchEvent(new Event("input", { bubbles: true }));
    }
    el.focus();
    set("");          // clear first so framework change detection sees the edit
    set(value);
    el.dispatchEvent(new Event("change", { bubbles: true }));
    if (journal) { __desirePageEditEnd(); }
    return "Filled";
}

async function __desireSelect({selector, value, ref}) {
    var el = await __desireResolveEl(selector, ref, null);
    if (!el || el.tagName !== "SELECT") return "Element not found or not a <select>";
    var journal = typeof __desirePageEditBegin === "function";
    if (journal) { __desirePageEditBegin(); __desirePageEditRecordElement(el); }
    // The model may pass either an option's value or its visible label.
    var match = Array.prototype.find.call(el.options, function (o) {
        return o.value === value || o.text.trim() === value;
    });
    if (!match) return "No option matching: " + value;
    var desc = Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, "value");
    if (desc && desc.set) { desc.set.call(el, match.value); } else { el.value = match.value; }
    el.dispatchEvent(new Event("input", { bubbles: true }));
    el.dispatchEvent(new Event("change", { bubbles: true }));
    if (journal) { __desirePageEditEnd(); }
    return "Selected: " + (match.text.trim() || match.value);
}

async function __desireSetChecked({selector, ref, text, checked}) {
    var el = await __desireResolveEl(selector, ref, text || null);
    if (!el) return "Element not found";
    var journal = typeof __desirePageEditBegin === "function";
    // 按文案命中 <label> 时（"影子勾选"/"同意条款"这类常见形态）向内找真正的
    // checkbox/radio——label 本身不是可勾选元素。
    if (el.tagName === "LABEL") {
        var inner = el.querySelector('input[type="checkbox"], input[type="radio"]');
        if (inner) el = inner;
    }
    function isBox() {
        return (el.tagName === "INPUT" && (el.type === "checkbox" || el.type === "radio")) ||
            el.getAttribute("role") === "checkbox" || el.getAttribute("role") === "switch";
    }
    if (!isBox()) return "Not a checkbox/radio/switch: " + el.tagName + (el.type ? "[" + el.type + "]" : "");
    function state() {
        if (el.tagName === "INPUT" && (el.type === "checkbox" || el.type === "radio")) return !!el.checked;
        return el.getAttribute("aria-checked") === "true";
    }
    if (typeof checked === "undefined" || checked === null || checked === "") {
        return state() ? "Checked" : "Unchecked";
    }
    var want = checked === true || checked === "true";
    if (state() === want) return "Already " + (want ? "checked" : "unchecked");
    if (journal) { __desirePageEditBegin(); __desirePageEditRecordElement(el); }
    el.click();  // 原生点击路径——站点自己的处理器才会触发
    if (journal) { __desirePageEditEnd(); }
    var now = state();
    return (now === want ? "Now " : "Failed to set — still ") + (now ? "checked" : "unchecked");
}


async function __desireHover({selector, ref, text}) {
    var el = await __desireResolveEl(selector, ref, text);
    if (!el) return "Element not found";
    el.scrollIntoView({ block: "center", behavior: "instant" });
    var r = el.getBoundingClientRect();
    var opts = {
        bubbles: true, cancelable: true, view: window,
        clientX: r.left + r.width / 2, clientY: r.top + r.height / 2
    };
    try {
        el.dispatchEvent(new PointerEvent("pointerover", opts));
        el.dispatchEvent(new MouseEvent("mouseover", opts));
        el.dispatchEvent(new MouseEvent("mouseenter", { bubbles: false, view: window, clientX: opts.clientX, clientY: opts.clientY }));
        el.dispatchEvent(new MouseEvent("mousemove", opts));
    } catch (err) {
        el.dispatchEvent(new MouseEvent("mouseover", { bubbles: true }));
    }
    return "Hovered";
}

async function __desireFocus({selector, ref}) {
    var el = await __desireResolveEl(selector, ref, null);
    if (!el) return "Element not found";
    el.focus();
    return "Focused";
}

async function __desireScroll({x, y}) {
    window.scrollTo(x, y);
    return "Scrolled";
}

async function __desireWaitForElement({selector, timeout}) {
    var start = Date.now();
    return await new Promise(function (resolve) {
        function check() {
            var el = document.querySelector(selector);
            if (el) return resolve("Found element");
            if (Date.now() - start > timeout) return resolve("Timeout");
            setTimeout(check, 200);
        }
        check();
    });
}

// 0.3.2 页面感知：网络静默——连续 quietMs 无进行中的 XHR/fetch 且无
// 新增节点变动。用 PerformanceObserver 兜资源加载，MutationObserver 兜
// SPA 渲染；两者都静默才算 idle。
// --- DOM inspection (read-only tier) ---

// Structured page snapshot for the AI agent: cleaned main-content text plus
// a capped list of visible interactive elements. Each element is tagged with
// a `data-desire-ref` attribute so the agent can act on it afterwards with
// click {ref: "e12"} — no selector crafting needed.
// Returns a JSON string (consumed by BrowserToolProvider.getPageSnapshot).
async function __desireSnapshot({maxChars, maxElements, ignoreSels, scope, rootRef, generation, frameLabel}) {
    maxChars = maxChars || 12000;
    maxElements = maxElements || 60;
    scope = scope || 'document';
    generation = generation || 'g0';
    frameLabel = frameLabel || 'main';
    var ignoredEls = [];
    try { (JSON.parse(ignoreSels || "[]") || []).forEach(function(sel) {
        __desireQueryAll(sel).forEach(function(el) { ignoredEls.push(el); });
    }); } catch (e) {}
    function isIgnored(el) {
        for (var k = 0; k < ignoredEls.length; k++) { if (ignoredEls[k].contains(el)) return true; }
        return false;
    }

    var rootEl = null;
    if (scope === 'subtree') {
        if (!rootRef) return JSON.stringify({error: "invalid-scope", reason: "subtree requires rootRef"});
        var rm = String(rootRef).match(/^([ef]\d+)@(g\d+)$/);
        if (!rm) return JSON.stringify({error: "stale-ref", reason: "legacy-ref"});
        if (!window.__desireRefGeneration || window.__desireRefGeneration !== rm[2]) {
            return JSON.stringify({error: "stale-ref", reason: window.__desireRefInvalidReason || "generation-replaced"});
        }
        var safeRoot = String(rootRef).replace(/\\/g, '\\\\').replace(/"/g, '\\"');
        var rootHits = __desireDeepQSA('[data-desire-ref="' + safeRoot + '"]');
        if (!rootHits.length) return JSON.stringify({error: "stale-ref", reason: "root-missing"});
        rootEl = rootHits[0];
    }

    function normalizeText(raw) {
        return (raw || "").replace(/[ \t]+/g, " ")
            .replace(/\n{3,}/g, "\n\n").trim();
    }
    function textWithIgnores(root) {
        if (!root) return "";
        if (!ignoredEls.length) return normalizeText(root.innerText || "");
        var c = root.cloneNode(true);
        (JSON.parse(ignoreSels || "[]") || []).forEach(function(sel){
            try { c.querySelectorAll(sel).forEach(function(e){ e.remove(); }); } catch (e) {}
        });
        c.querySelectorAll('br').forEach(function(e){ e.replaceWith('\n'); });
        ['p','div','li','tr','section','article','h1','h2','h3','h4','h5','h6','pre','blockquote'].forEach(function(t){
            c.querySelectorAll(t).forEach(function(e){
                e.insertBefore(document.createTextNode('\n'), e.firstChild);
                e.appendChild(document.createTextNode('\n'));
            });
        });
        return normalizeText(c.textContent || "");
    }
    function viewportText() {
        var chunks = [];
        var H = window.innerHeight, W = window.innerWidth;
        var body = (scope === 'subtree' && rootEl) ? rootEl : document.body;
        if (!body) return "";
        var walker = document.createTreeWalker(body, NodeFilter.SHOW_TEXT, null);
        var node;
        while ((node = walker.nextNode())) {
            var p = node.parentElement;
            if (!p || isIgnored(p)) continue;
            var tag = p.tagName ? p.tagName.toLowerCase() : "";
            if (tag === 'script' || tag === 'style' || tag === 'noscript') continue;
            var val = (node.nodeValue || "").trim();
            if (!val) continue;
            var st = window.getComputedStyle(p);
            if (st && (st.visibility === 'hidden' || st.display === 'none')) continue;
            var r = p.getBoundingClientRect();
            if (r.bottom <= 0 || r.right <= 0 || r.top >= H || r.left >= W) continue;
            chunks.push(val);
        }
        return normalizeText(chunks.join(" "));
    }

    var text = "";
    var textTruncated = false;
    if (scope === 'viewport') {
        text = viewportText();
    } else {
        var root = null;
        if (scope === 'subtree') {
            root = rootEl;
        } else if (scope === 'full_page') {
            root = document.body;
        } else {
            var bestScore = -Infinity;
            var candidates = document.querySelectorAll(
                "article, [role=main], main, .post, .article, .content, #content, #article");
            for (var c = 0; c < candidates.length; c++) {
                var el = candidates[c];
                var t = el.innerText || "";
                var score = t.length - el.querySelectorAll("a").length * 20;
                if (score > bestScore && t.trim().length > 80) { bestScore = score; root = el; }
            }
            if (!root) root = document.body;
        }
        text = textWithIgnores(root || document.body);
    }
    if (text.length > maxChars) {
        text = text.substring(0, maxChars) + "…[truncated]";
        textTruncated = true;
    }

    // New snapshot invalidates previous refs in this document and establishes a new generation.
    var stale = __desireDeepQSA("[data-desire-ref]");
    for (var s = 0; s < stale.length; s++) {
        try { stale[s].removeAttribute("data-desire-ref"); } catch (err0) {}
    }
    window.__desireRefGeneration = generation;
    window.__desireRefInvalidReason = null;

    var selector = "a[href], button, input, select, textarea, summary, " +
                   "[role=button], [onclick], [contenteditable=true]";
    var all = __desireDeepQSA(selector);
    var elements = [];
    var considered = 0;
    var elementsTruncated = false;
    var H = window.innerHeight, W = window.innerWidth;
    for (var i = 0; i < all.length; i++) {
        var e = all[i];
        if (isIgnored(e)) continue;
        if (scope === 'subtree' && rootEl && !__desireInsideRoot(rootEl, e)) continue;
        var rect = e.getBoundingClientRect();
        if (rect.width < 2 || rect.height < 2) continue;
        var style = window.getComputedStyle(e);
        if (style.visibility === "hidden" || style.display === "none") continue;
        if (scope === 'viewport' && !(rect.bottom > 0 && rect.right > 0 && rect.top < H && rect.left < W)) continue;
        considered++;
        if (elements.length >= maxElements) { elementsTruncated = true; continue; }
        var refId = "e" + (elements.length + 1) + "@" + generation;
        try { e.setAttribute("data-desire-ref", refId); } catch (err) {}
        var label = (e.getAttribute("aria-label") || e.innerText || e.value ||
                     e.placeholder || e.getAttribute("title") || "")
                    .trim().replace(/\s+/g, " ").substring(0, 80);
        var tag = e.tagName.toLowerCase();
        if (tag === "input") tag = "input[" + (e.type || "text") + "]";
        if (!label && (e.type === "checkbox" || e.type === "radio")) {
            var wrap = e.closest("label");
            if (wrap) {
                label = (wrap.innerText || "").trim().replace(/\s+/g, " ").substring(0, 80);
            }
        }
        var entry = { ref: refId, tag: tag, text: label };
        var inView = rect.top >= 0 && rect.left >= 0 &&
                     rect.bottom <= H && rect.right <= W;
        entry.view = inView ? 1 : 0;
        var pressed = e.getAttribute("aria-pressed");
        if (pressed !== null) entry.pressed = pressed;
        if (e.type === "checkbox" || e.type === "radio") entry.checked = !!e.checked;
        var ariaChecked = e.getAttribute("aria-checked");
        if (ariaChecked !== null) entry.checked = ariaChecked === "true";
        var loc = __desireStableLocator(e);
        if (loc) entry.locator = loc;
        elements.push(entry);
    }

    return JSON.stringify({
        schema: "desire-page-snapshot/2",
        generation: generation,
        scope: { kind: scope, root: rootRef || null, frame: frameLabel },
        title: document.title || "",
        url: location.href,
        viewport: {
            width: window.innerWidth,
            height: window.innerHeight,
            scrollX: window.scrollX,
            scrollY: window.scrollY
        },
        truncation: { text: textTruncated, elements: elementsTruncated },
        counts: { elementsConsidered: considered, elementsReturned: elements.length },
        text: text,
        elements: elements
    });
}

async function __desireExtract({selector}) {
    var els = document.querySelectorAll(selector);
    return Array.from(els).map(function (e) {
        return e.textContent.trim();
    }).filter(Boolean).join("\n---\n");
}

async function __desireFindElements({selector}) {
    var els = document.querySelectorAll(selector);
    if (els.length === 0) return "No elements found";
    var first = els[0].textContent.trim().substring(0, 200);
    return "Found " + els.length + " elements. First: " + first;
}

// --- Comment / chat extraction & posting ---
//
// Heuristic, site-agnostic support for the highest-frequency agent tasks:
// summarizing comment sections and web-chat conversations, and posting
// replies. Class-name patterns cover the common shapes (bilibili, weibo,
// zhihu, news sites, service-chat widgets) without per-site rules.

// Largest visible container whose class/id mentions comments/replies.
function __desireFindCommentRoot() {
    var cands = document.querySelectorAll(
        "[id*='comment' i], [class*='comment' i], [class*='reply' i], [class*='Comment' i]");
    var best = null, bestLen = 200;   // must look like real content
    for (var i = 0; i < cands.length; i++) {
        var el = cands[i];
        var rect = el.getBoundingClientRect();
        if (rect.width < 100 || rect.height < 60) continue;
        var len = (el.innerText || "").length;
        if (len > bestLen) { bestLen = len; best = el; }
    }
    return best;
}

function __desireItemAuthor(item) {
    var a = item.querySelector("[class*='name' i], [class*='user' i], [class*='author' i], [class*='nick' i], [class*='sender' i]");
    var t = a ? (a.innerText || "").trim().split("\n")[0] : "";
    return t.substring(0, 40);
}

function __desireItemText(item) {
    // Clone and strip the furniture (author/time/likes/actions/avatar) so
    // the remaining text IS the comment/message body — robust across
    // markup where the content node has no recognizable class.
    var clone = item.cloneNode(true);
    var junk = clone.querySelectorAll(
        "[class*='time' i], [class*='date' i], [class*='like' i], [class*='praise' i], " +
        "[class*='digg' i], [class*='agree' i], [class*='action' i], [class*='avatar' i], " +
        "[class*='reply' i], [class*='floor' i], time, img, svg");
    for (var j = 0; j < junk.length; j++) {
        try { junk[j].remove(); } catch (err) {}
    }
    return (clone.innerText || "").trim().replace(/\n{2,}/g, "\n").substring(0, 500);
}

// Dedupe overlapping hits (an item containing a previously picked item, or
// nested inside one) so a comment isn't listed twice.
function __desirePushUnique(list, seen, item) {
    for (var i = 0; i < seen.length; i++) {
        if (seen[i] === item) return;
        if (seen[i].contains(item) || item.contains(seen[i])) return;
    }
    seen.push(item);
    list.push(item);
}

async function __desireGetComments({maxItems}) {
    maxItems = maxItems || 50;
    var root = __desireFindCommentRoot();
    if (!root) return "";
    var hits = root.querySelectorAll(
        "[class*='item' i], [class*='comment' i], [class*='reply' i], li, article, [class*='cell' i]");
    var seen = [], picked = [];
    for (var i = 0; i < hits.length && picked.length < maxItems; i++) {
        var it = hits[i];
        var r = it.getBoundingClientRect();
        if (r.width < 50 || r.height < 20) continue;
        var text = __desireItemText(it);
        if (text.length < 2) continue;
        var before = picked.length;
        __desirePushUnique(picked, seen, it);
        if (picked.length === before) continue;
    }
    var items = [];
    for (var k = 0; k < picked.length; k++) {
        var el = picked[k];
        var timeEl = el.querySelector("time, [class*='time' i], [class*='date' i]");
        var likeEl = el.querySelector("[class*='like' i], [class*='praise' i], [class*='digg' i], [class*='agree' i]");
        var entry = {
            author: __desireItemAuthor(el),
            text: __desireItemText(el)
        };
        var t = timeEl ? ((timeEl.getAttribute && timeEl.getAttribute("datetime")) || timeEl.innerText || "") : "";
        if (t.trim()) entry.time = t.trim().substring(0, 30);
        var l = likeEl ? (likeEl.innerText || "").trim() : "";
        if (l) entry.likes = l.substring(0, 12);
        items.push(entry);
    }
    if (items.length === 0) {
        // Structured extraction failed but a comment area exists — hand the
        // model the raw text so it can still summarize.
        return JSON.stringify({
            note: "unstructured",
            text: (root.innerText || "").substring(0, 6000)
        });
    }
    return JSON.stringify({ count: items.length, items: items });
}

async function __desireGetConversation({maxItems}) {
    maxItems = maxItems || 100;
    var cands = document.querySelectorAll(
        "[class*='message' i], [class*='msg' i], [class*='chat' i], [class*='bubble' i], [class*='conversation' i], [class*='im-' i]");
    var root = null, bestLen = 150;
    for (var i = 0; i < cands.length; i++) {
        var r = cands[i].getBoundingClientRect();
        if (r.width < 150 || r.height < 80) continue;
        var len = (cands[i].innerText || "").length;
        if (len > bestLen) { bestLen = len; root = cands[i]; }
    }
    if (!root) return "";
    var hits = root.querySelectorAll(
        "[class*='message' i], [class*='msg' i], [class*='bubble' i], [class*='item' i], li");
    var seen = [], picked = [];
    for (var j = 0; j < hits.length && picked.length < maxItems; j++) {
        var it = hits[j];
        var rc = it.getBoundingClientRect();
        if (rc.width < 30 || rc.height < 12) continue;
        __desirePushUnique(picked, seen, it);
    }
    var items = [];
    for (var k = 0; k < picked.length; k++) {
        var el = picked[k];
        var cls = (el.className && el.className.baseVal !== undefined)
            ? el.className.baseVal : String(el.className || "");
        var mine = /(self|mine|right|outgoing|send|own)/i.test(cls) ||
                   (el.parentElement && /(self|mine|right|outgoing|send|own)/i.test(String(el.parentElement.className || "")));
        var sender = __desireItemAuthor(el);
        var text = __desireItemText(el);
        if (!text) continue;
        var entry = { text: text };
        if (sender) entry.sender = sender;
        entry.mine = !!mine;
        items.push(entry);
    }
    if (items.length === 0) {
        return JSON.stringify({
            note: "unstructured",
            text: (root.innerText || "").substring(0, 6000)
        });
    }
    return JSON.stringify({ count: items.length, items: items });
}

// Types `text` into the page's comment / reply / chat box and — when
// `submit` is set — reports the submit button's rect so Swift can dispatch
// a TRUSTED click on it (falls back to an Enter key event in-page when the
// page has no visible submit button).
// Contenteditable editors (Draft.js / ProseMirror / Lexical / bilibili's
// comment box) are handled via execCommand('insertText'), which fires the
// beforeinput/input events those frameworks listen for — naive value
// writes are ignored by them.
async function __desirePostComment({text, submit}) {    var inputs = document.querySelectorAll('textarea, [contenteditable="true"], [contenteditable=""]');
    var re = /(评论|回复|说点什么|留言|吐槽|发条|写下|发言|聊天|说说|comment|reply|message|say something|type)/i;
    var best = null, bestScore = -Infinity;
    for (var i = 0; i < inputs.length; i++) {
        var el = inputs[i];
        var r = el.getBoundingClientRect();
        if (r.width < 60 || r.height < 16) continue;
        var style = window.getComputedStyle(el);
        if (style.visibility === "hidden" || style.display === "none") continue;
        var score = 0;
        var ph = (el.placeholder || el.getAttribute("placeholder") ||
                  el.getAttribute("data-placeholder") || el.getAttribute("aria-label") || "");
        if (re.test(ph)) score += 50;
        if (el.closest("[class*='comment' i], [id*='comment' i], [class*='reply' i], [class*='chat' i], [class*='editor' i], form")) score += 30;
        if (el.isContentEditable) score += 5;   // modern comment boxes
        score += Math.min(r.top, 2000) * 0.01;  // lower on page = likelier
        if (score > bestScore) { bestScore = score; best = el; }
    }
    if (!best) {
        return JSON.stringify({ status: "No comment or chat input found on this page", submitRect: null });
    }

    best.scrollIntoView({ block: "center", behavior: "instant" });
    best.focus();
    if (best.isContentEditable) {
        // Collapse the caret to the end, then type through the editing API.
        var sel = window.getSelection();
        var range = document.createRange();
        range.selectNodeContents(best);
        range.collapse(false);
        sel.removeAllRanges();
        sel.addRange(range);
        var ok = false;
        try { ok = document.execCommand("insertText", false, text); } catch (err) {}
        if (!ok) {
            best.dispatchEvent(new InputEvent("beforeinput", { bubbles: true, cancelable: true, inputType: "insertText", data: text }));
            best.appendChild(document.createTextNode(text));
            best.dispatchEvent(new InputEvent("input", { bubbles: true, inputType: "insertText", data: text }));
        }
    } else {
        var proto = best instanceof HTMLTextAreaElement
            ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
        var desc = Object.getOwnPropertyDescriptor(proto, "value");
        if (desc && desc.set) { desc.set.call(best, text); } else { best.value = text; }
        best.dispatchEvent(new Event("input", { bubbles: true }));
        best.dispatchEvent(new Event("change", { bubbles: true }));
    }

    if (!submit) {
        return JSON.stringify({ status: "Typed (not submitted)", submitRect: null });
    }

    // Submit button: short verb labels only, near the editor.
    var scope = best.closest("form") || best.parentElement;
    var btnRe = /^(发送|发表|回复|评论|发布|提交|确定|发送语音|send|post|reply|submit|comment|publish)\s*:?\s*$/i;
    var btn = null;
    for (var hop = 0; hop < 4 && !btn && scope; hop++) {
        var buttons = scope.querySelectorAll("button, [role=button], input[type=submit], a[class*='btn' i], [class*='send' i], [class*='submit' i]");
        for (var b = 0; b < buttons.length; b++) {
            var label = ((buttons[b].innerText || buttons[b].value || "")).trim();
            if (label.length <= 8 && btnRe.test(label)) { btn = buttons[b]; break; }
        }
        scope = scope.parentElement;
    }
    if (btn) {
        btn.scrollIntoView({ block: "center", behavior: "instant" });
        var br = btn.getBoundingClientRect();
        return JSON.stringify({
            status: "Typed into the " + (best.isContentEditable ? "editor" : "input box"),
            submitRect: { x: br.left, y: br.top, w: br.width, h: br.height }
        });
    }
    // No visible button — many chat UIs submit on Enter.
    var enterOpts = { bubbles: true, cancelable: true, key: "Enter", code: "Enter", keyCode: 13, which: 13 };
    best.dispatchEvent(new KeyboardEvent("keydown", enterOpts));
    best.dispatchEvent(new KeyboardEvent("keypress", enterOpts));
    best.dispatchEvent(new KeyboardEvent("keyup", enterOpts));
    return JSON.stringify({ status: "Typed (pressed Enter to send)", submitRect: null });
}

// --- Agent visibility & navigation planning ---

// Extract up to `maxItems` visible links as {text, href} — lets the agent
// plan navigation ("which link goes to the settings page?") without
// dumping raw HTML.
async function __desireGetLinks({maxItems}) {
    maxItems = maxItems || 50;
    var all = document.querySelectorAll("a[href]");
    var items = [];
    var seen = {};
    for (var i = 0; i < all.length && items.length < maxItems; i++) {
        var a = all[i];
        var rect = a.getBoundingClientRect();
        if (rect.width < 2 || rect.height < 2) continue;
        var style = window.getComputedStyle(a);
        if (style.visibility === "hidden" || style.display === "none") continue;
        var href = a.href || "";
        if (!href || href.indexOf("javascript:") === 0) continue;
        // Same page anchors are noise for navigation planning.
        if (href.split("#")[0] === location.href.split("#")[0] && href.indexOf("#") !== -1) continue;
        var text = (a.innerText || a.getAttribute("aria-label") || a.getAttribute("title") || "")
            .trim().replace(/\s+/g, " ").substring(0, 80);
        if (!text) continue;
        var key = text + "|" + href;
        if (seen[key]) continue;
        seen[key] = true;
        items.push({ text: text, href: href.substring(0, 300) });
    }
    return JSON.stringify({ count: items.length, links: items });
}

// Scroll the target into view and flash a temporary outline so the USER can
// see which element the agent is about to act on. Purely visual — returns
// "" when nothing resolves (callers treat that as "not found").
async function __desireHighlight({selector, ref, text}) {
    var el = await __desireResolveEl(selector, ref, text);
    if (!el) return "";
    el.scrollIntoView({ block: "center", behavior: "instant" });
    // Inject into the ELEMENT's document — the element may live inside a
    // same-origin iframe, whose stylesheet is separate from the main frame.
    var doc = el.ownerDocument;
    var id = "desire-highlight-style";
    if (!doc.getElementById(id)) {
        var s = doc.createElement("style");
        s.id = id;
        s.textContent = "@keyframes desireFlash{0%,100%{outline-color:rgba(255,149,0,0)}" +
            "20%,60%{outline-color:rgba(255,149,0,0.95)}40%,80%{outline-color:rgba(255,149,0,0.35)}}" +
            ".desire-flash{outline:3px solid rgba(255,149,0,0) !important;" +
            "outline-offset:2px !important;border-radius:4px !important;" +
            "animation:desireFlash 1.6s ease-in-out 2 !important;}";
        (doc.head || doc.documentElement).appendChild(s);
    }
    el.classList.add("desire-flash");
    setTimeout(function () { el.classList.remove("desire-flash"); }, 3400);
    return "Highlighted";
}

// --- Same-origin iframe penetration ---
// dom-tools.js is injected per-frame (forMainFrameOnly: false), but tools
// are invoked in the MAIN frame. These helpers let main-frame resolution
// reach elements living inside same-origin iframes (payment forms, embeds)
// and compute page-space rects with the frame offset folded in.

function __desireAllDocs() {
    var docs = [document];
    for (var i = 0; i < window.frames.length && docs.length < 6; i++) {
        try {
            var d = window.frames[i].document;
            if (d) docs.push(d);
        } catch (err) {}   // cross-origin frame — inaccessible by design
    }
    return docs;
}

// --- Deep piercing (open shadow DOM + same-origin iframes, recursive) ---
// 现代站点（组件库/企业后台）把控件放进 open shadow root，通用工具若只查
// document 就是"看不见"。这里 BFS 收集所有可访问根：document → 同源 iframe
// 的 document（含嵌套）→ 任意层级的 open shadowRoot。
function __desireCollectRoots() {
    var roots = [document];
    var i = 0;
    while (i < roots.length) {
        var root = roots[i++];
        var all;
        try { all = root.querySelectorAll("*"); } catch (err) { continue; }
        for (var j = 0; j < all.length; j++) {
            var el = all[j];
            if (el.shadowRoot) roots.push(el.shadowRoot);
            if (el.tagName === "IFRAME") {
                try {
                    var d = el.contentDocument;
                    if (d && d.body) roots.push(d);
                } catch (err2) {}   // cross-origin — by design
            }
        }
    }
    return roots;
}

// Deep querySelectorAll：跨所有根的并集（文档序优先，root 收集序次之）。
function __desireDeepQSA(selector) {
    var out = [];
    var roots = __desireCollectRoots();
    for (var i = 0; i < roots.length; i++) {
        try {
            var found = roots[i].querySelectorAll(selector);
            for (var j = 0; j < found.length; j++) out.push(found[j]);
        } catch (err) {}
    }
    return out;
}

// 单个根的可见文本拼装：iframe document 走 body.innerText；shadow root 逐叶
// 收集 innerText（跳过 script/style/template，避免样式表文本污染匹配）。
function __desireRootText(root) {
    if (root.body) return root.body.innerText || "";
    var out = [];
    (function walk(node) {
        var kids = node.children || [];
        for (var i = 0; i < kids.length; i++) {
            var el = kids[i];
            var tag = el.tagName;
            if (tag === "SCRIPT" || tag === "STYLE" || tag === "NOSCRIPT" || tag === "TEMPLATE") continue;
            if (el.children.length === 0) {
                var t = (el.innerText !== undefined ? el.innerText : el.textContent) || "";
                if (t) out.push(t);
            } else {
                walk(el);
            }
        }
    })(root);
    return out.join(" ");
}

function __desireDeepText() {
    var roots = __desireCollectRoots();
    var parts = [];
    for (var i = 0; i < roots.length; i++) parts.push(__desireRootText(roots[i]));
    return parts.join("\n");
}

// Bounding rect in PAGE coordinates: folds in same-origin frame offsets so
// trusted mouse clicks land on the right spot even inside embeds.
function __desirePageRect(el) {
    var r = el.getBoundingClientRect();
    var left = r.left, top = r.top;
    var win = el.ownerDocument.defaultView;
    while (win && win.frameElement) {
        var fr = win.frameElement.getBoundingClientRect();
        left += fr.left;
        top += fr.top;
        win = win.parent;
    }
    return { left: left, top: top, width: r.width, height: r.height };
}

async function __desireWaitForText({text, timeout}) {
    timeout = timeout || 8000;
    var start = Date.now();
    return await new Promise(function (resolve) {
        function check() {
            // 大小写不敏感（0.3.2）；文案可能在 shadow DOM 里渲染（组件库站点），
            // 用深文本（document + 同源 iframe + open shadow）。
            var body = __desireDeepText().toLowerCase();
            var needle = (text || "").toLowerCase();
            if (needle && body.indexOf(needle) !== -1) return resolve("Found text");
            if (Date.now() - start > timeout) return resolve("Timeout waiting for text");
            setTimeout(check, 250);
        }
        check();
    });
}

// 等选择器出现（深穿透：shadow / 同源 iframe 都算）——动态渲染表单/列表
// 的"先等元素再动手"。超时返回文案而不是抛错（工具层原样带回）。
async function __desireWaitForSelector({selector, timeout}) {
    timeout = timeout || 8000;
    var start = Date.now();
    return await new Promise(function (resolve) {
        function check() {
            if (!selector) return resolve("No selector given");
            var hits = __desireDeepQSA(selector);
            if (hits.length > 0) return resolve("Found element");
            if (Date.now() - start > timeout) return resolve("Timeout waiting for element");
            setTimeout(check, 250);
        }
        check();
    });
}

// 站点存储盘点：localStorage / sessionStorage / JS 可见 cookies。
// 默认只列**键名与长度**（值可能含令牌——要看某个键的值就显式传 key）；
// httpOnly cookie 对 JS 不可见，返回里注明。
async function __desireReadStorage({what, key, maxItems}) {
    what = what || "localStorage";
    maxItems = maxItems || 60;
    key = String(key || "").trim();
    var store = null;
    if (what === "localstorage" || what === "localStorage") store = window.localStorage;
    else if (what === "sessionstorage" || what === "sessionStorage") store = window.sessionStorage;
    if (store) {
        var label = store === window.localStorage ? "localStorage" : "sessionStorage";
        if (key) {
            var v = store.getItem(key);
            if (v === null) return "No such key in " + label + ": " + key;
            return key + " = " + (v.length > 2000 ? v.substring(0, 2000) + "…" : v);
        }
        var names = [];
        for (var i = 0; i < store.length && names.length < maxItems; i++) {
            var k = store.key(i);
            var val = store.getItem(k) || "";
            names.push(k + " (" + val.length + " chars)");
        }
        return label + ": " + store.length + " key(s)" + (names.length ? "\n- " + names.join("\n- ") : "");
    }
    if (what === "cookies" || what === "cookie") {
        var raw = document.cookie || "";
        var parts = raw ? raw.split("; ") : [];
        if (key) {
            for (var c = 0; c < parts.length; c++) {
                var eq = parts[c].indexOf("=");
                if (eq > 0 && parts[c].substring(0, eq) === key) {
                    return key + " = " + parts[c].substring(eq + 1);
                }
            }
            return "No JS-visible cookie named " + key + " (httpOnly cookies are invisible here)";
        }
        var out = [];
        for (var c2 = 0; c2 < parts.length && out.length < maxItems; c2++) {
            var eq2 = parts[c2].indexOf("=");
            out.push(eq2 > 0 ? parts[c2].substring(0, eq2) + " (" + (parts[c2].length - eq2 - 1) + " chars)" : parts[c2]);
        }
        return "cookies (JS-visible): " + parts.length +
            (out.length ? "\n- " + out.join("\n- ") : "") +
            "\n(httpOnly cookies are not visible to page scripts)";
    }
    return "Unknown storage type: " + what + " (use localStorage / sessionStorage / cookies)";
}

// Extract every visible form field with its identity (name/id/placeholder/
// label) and — for <select> — the first options. Fields get data-desire-ref
// ids so fill {ref} targets them directly. Use before fillForm-style work.
async function __desireGetFormFields({generation}) {
    generation = generation || 'g0';
    var stale = __desireDeepQSA("[data-desire-ref]");
    for (var s = 0; s < stale.length; s++) {
        try { stale[s].removeAttribute("data-desire-ref"); } catch (err0) {}
    }
    window.__desireRefGeneration = generation;
    window.__desireRefInvalidReason = null;
    var all = document.querySelectorAll("input:not([type=hidden]), textarea, select");
    var fields = [];
    for (var i = 0; i < all.length && fields.length < 40; i++) {
        var el = all[i];
        var rect = el.getBoundingClientRect();
        if (rect.width < 4 || rect.height < 4) continue;
        var style = window.getComputedStyle(el);
        if (style.visibility === "hidden" || style.display === "none") continue;
        var refId = "f" + (fields.length + 1) + "@" + generation;
        try { el.setAttribute("data-desire-ref", refId); } catch (err) {}
        var type = el.tagName.toLowerCase();
        if (type === "input") type = "input[" + (el.type || "text") + "]";
        var label = "";
        if (el.labels && el.labels.length > 0) label = el.labels[0].innerText || "";
        if (!label) {
            var lbl = el.closest("label");
            if (lbl) label = lbl.innerText || "";
        }
        if (!label) {
            var ph = el.getAttribute("placeholder") || el.getAttribute("aria-label") || "";
            label = ph;
        }
        var entry = {
            ref: refId, tag: type,
            name: el.name || "", id: el.id || "",
            label: label.trim().replace(/\s+/g, " ").substring(0, 60),
            value: String(el.value || "").substring(0, 80),
            required: !!el.required
        };
        if (el.tagName === "SELECT") {
            var opts = [];
            for (var o = 0; o < el.options.length && o < 8; o++) {
                opts.push(el.options[o].text.trim().substring(0, 40));
            }
            entry.options = opts;
        }
        fields.push(entry);
    }
    return JSON.stringify({ count: fields.length, fields: fields });
}

// --- Media (video/audio) extraction ---

// On-demand DOM + metadata scan for media addresses. Complements the
// always-on network sniffer (media-sniffer.js): this catches <video>/<source>
// elements, media-file links, og:video / twitter:player:stream meta tags,
// and JSON-LD VideoObject contentUrl. blob: sources are reported (flagged)
// because the network sniffer is what holds the REAL addresses behind them.
async function __desireScanMedia() {
    var MEDIA_EXT = /\.(mp4|webm|mkv|mov|m4v|flv|avi|ts|m3u8|mpd|mp3|m4a|aac|flac|wav|ogg|opus)(\?|#|$)/i;
    var out = [], seen = {};
    function add(url, source, mime) {
        if (!url || typeof url !== "string") return;
        if (url.indexOf("data:") === 0) return;
        if (seen[url]) return;
        seen[url] = 1;
        var kind = "video";
        if (/\.m3u8|\.mpd/i.test(url) || /mpegurl|dash/i.test(mime || "")) kind = "stream";
        else if (/^audio\//i.test(mime || "") || /\.(mp3|m4a|aac|flac|wav|ogg|opus)(\?|#|$)/i.test(url)) kind = "audio";
        out.push({ url: url.substring(0, 4000), source: source, mime: (mime || "").substring(0, 100), kind: kind, isBlob: url.indexOf("blob:") === 0 });
    }

    // YouTube: ytInitialPlayerResponse carries signed stream URLs.
    //  - formats:       PROGRESSIVE (video+audio in one file — directly
    //                   downloadable & playable, usually 360p/720p)
    //  - adaptiveFormats: DASH tracks (1080p+ video WITHOUT audio, or audio
    //                   only) — exportable per-track, muxing needs an
    //                   external tool.
    try {
        var sd = (window.ytInitialPlayerResponse || {}).streamingData;
        if (sd) {
            var formats = sd.formats || [];
            for (var fi = 0; fi < formats.length; fi++) {
                var f = formats[fi];
                if (!f.url) continue;
                var q = f.qualityLabel ? " " + f.qualityLabel : "";
                out.push({ url: f.url.substring(0, 4000), source: "youtube-progressive" + q + " (video+audio)", mime: (f.mimeType || "").substring(0, 100), kind: "video", isBlob: false });
            }
            var adaptive = sd.adaptiveFormats || [];
            for (var ai = 0; ai < adaptive.length && ai < 20; ai++) {
                var af = adaptive[ai];
                if (!af.url) continue;
                var m = af.mimeType || "";
                var isAudio = m.indexOf("audio") === 0;
                var tag = isAudio ? "audio-only" : (af.qualityLabel ? af.qualityLabel + " video-only" : "video-only");
                out.push({ url: af.url.substring(0, 4000), source: "youtube-adaptive (" + tag + "; separate track)", mime: m.substring(0, 100), kind: isAudio ? "audio" : "video", isBlob: false });
            }
        }
    } catch (ytErr) {}

    // Media elements, including inside Shadow DOM (modern players mount in
    // shadow roots that querySelectorAll cannot pierce) and same-origin
    // iframe documents.
    function scanMediaDoc(doc, label) {
        var mediaEls = doc.querySelectorAll("video, audio, source");
        for (var i = 0; i < mediaEls.length; i++) {
            var el = mediaEls[i];
            add(el.currentSrc || el.src || "", label + "<" + el.tagName.toLowerCase() + ">", "");
        }
    }
    function scanShadow(root, depth) {
        if (depth > 6) return;
        try {
            var els = root.querySelectorAll("video, audio, source");
            for (var i = 0; i < els.length; i++) {
                add(els[i].currentSrc || els[i].src || "", "dom<shadow>", "");
            }
            var hosts = root.querySelectorAll("*");
            for (var h = 0; h < hosts.length && h < 3000; h++) {
                if (hosts[h].shadowRoot) scanShadow(hosts[h].shadowRoot, depth + 1);
            }
        } catch (err) {}
    }
    var docs = __desireAllDocs();
    for (var d = 0; d < docs.length; d++) {
        scanMediaDoc(docs[d], d === 0 ? "dom" : "dom<iframe>");
        try { scanShadow(docs[d], 0); } catch (err2) {}
    }
    var anchors = document.querySelectorAll("a[href]");
    for (var a = 0; a < anchors.length; a++) {
        var href = anchors[a].href || "";
        if (MEDIA_EXT.test(href)) add(href, "link", "");
    }
    var metas = document.querySelectorAll("meta[property='og:video:secure_url'], meta[property='og:video:url'], meta[property='og:video'], meta[name='twitter:player:stream']");
    for (var m = 0; m < metas.length; m++) {
        add(metas[m].content || "", "meta", "");
    }
    var ldScripts = document.querySelectorAll("script[type='application/ld+json']");
    for (var j = 0; j < ldScripts.length; j++) {
        try {
            var data = JSON.parse(ldScripts[j].textContent);
            var nodes = Array.isArray(data) ? data : [data];
            for (var n = 0; n < nodes.length; n++) {
                var node = nodes[n] || {};
                if (/VideoObject|Movie|Clip/i.test(node["@type"] || "") && node.contentUrl) {
                    add(node.contentUrl, "jsonld", node.encodingFormat || "");
                }
            }
        } catch (err) {}
    }
    return JSON.stringify({ count: out.length, items: out });
}

// --- Deep data extraction ---

async function __desireGetTables({maxTables}) {
    maxTables = maxTables || 5;
    var tables = document.querySelectorAll("table");
    var out = [];
    for (var t = 0; t < tables.length && out.length < maxTables; t++) {
        var rows = tables[t].querySelectorAll("tr");
        if (rows.length < 2) continue;
        var data = [];
        for (var r = 0; r < rows.length && r < 30; r++) {
            var cells = rows[r].querySelectorAll("th, td");
            var row = [];
            for (var c = 0; c < cells.length && c < 12; c++) {
                row.push((cells[c].innerText || "").trim().replace(/\s+/g, " ").substring(0, 120));
            }
            if (row.some(function (v) { return v.length > 0; })) data.push(row);
        }
        if (data.length >= 2) out.push({ rows: data.length, data: data });
    }
    return out.length ? JSON.stringify({ count: out.length, tables: out }) : "No data tables found";
}

async function __desireGetImages({maxItems}) {
    maxItems = maxItems || 40;
    var imgs = document.querySelectorAll("img");
    var out = [], seen = {};
    for (var i = 0; i < imgs.length && out.length < maxItems; i++) {
        var el = imgs[i];
        var src = el.currentSrc || el.src || "";
        if (!src || src.indexOf("data:") === 0) continue;
        var rect = el.getBoundingClientRect();
        if (rect.width < 32 || rect.height < 32) continue;
        if (seen[src]) continue;
        seen[src] = 1;
        out.push({
            src: src.substring(0, 400),
            alt: (el.alt || "").substring(0, 80),
            width: Math.round(rect.width), height: Math.round(rect.height)
        });
    }
    return out.length ? JSON.stringify({ count: out.length, images: out }) : "No images found";
}

async function __desireGetElementHTML({selector, ref, text, maxLength}) {
    var el = await __desireResolveEl(selector, ref, text);
    if (!el) return "Element not found";
    var html = el.outerHTML || "";
    return html.length > (maxLength || 6000) ? html.substring(0, maxLength || 6000) + "…[truncated]" : html;
}

async function __desirePageToMarkdown() {
    var root = document.querySelector("article, main, [role=main]") || document.body;
    if (!root) return "No content";
    function inline(node) {
        var text = "";
        for (var child = node.firstChild; child; child = child.nextSibling) {
            if (child.nodeType === 3) { text += child.nodeValue.replace(/\s+/g, " "); continue; }
            if (child.nodeType !== 1) continue;
            var tag = child.tagName.toLowerCase();
            if (tag === "script" || tag === "style" || tag === "noscript") continue;
            if (tag === "br") { text += "\n"; continue; }
            if (tag === "a") {
                var href = child.getAttribute("href") || "";
                var label = inline(child).trim();
                text += (href && label) ? "[" + label + "](" + href + ")" : label;
                continue;
            }
            if (tag === "strong" || tag === "b") {
                var bold = inline(child).trim();
                if (bold) text += "**" + bold + "**";
                continue;
            }
            if (tag === "em" || tag === "i") {
                var italic = inline(child).trim();
                if (italic) text += "*" + italic + "*";
                continue;
            }
            if (tag === "code") { text += "`" + child.textContent + "`"; continue; }
            text += inline(child);
        }
        return text;
    }
    var out = [];
    var blocks = root.querySelectorAll("h1,h2,h3,h4,h5,h6,p,li,pre,blockquote,hr,img");
    for (var i = 0; i < blocks.length; i++) {
        var el = blocks[i];
        if (el.closest("nav, footer, aside")) continue;
        var style = window.getComputedStyle(el);
        if (style && style.display === "none") continue;
        var tag = el.tagName.toLowerCase();
        if (/^h[1-6]$/.test(tag)) {
            var level = parseInt(tag.charAt(1), 10);
            var heading = inline(el).trim();
            if (heading) out.push("#".repeat(level) + " " + heading);
        } else if (tag === "p") {
            var para = inline(el).trim();
            if (para) out.push(para);
        } else if (tag === "li") {
            var item = inline(el).trim();
            if (item) out.push("- " + item);
        } else if (tag === "pre") {
            out.push("```\n" + el.textContent.replace(/\s+$/, "") + "\n```");
        } else if (tag === "blockquote") {
            var quote = inline(el).trim();
            if (quote) out.push("> " + quote);
        } else if (tag === "hr") {
            out.push("---");
        } else if (tag === "img") {
            var src = el.currentSrc || el.src || "";
            if (src) out.push("![" + (el.alt || "") + "](" + src + ")");
        }
    }
    var markdown = out.join("\n\n").replace(/\n{3,}/g, "\n\n").substring(0, 200000);
    return JSON.stringify({
        title: document.title || "",
        url: location.href || "",
        markdown: markdown
    });
}

async function __desireGetPageMeta() {
    function meta(sel) {
        var el = document.querySelector(sel);
        return el ? (el.getAttribute("content") || "").substring(0, 300) : "";
    }
    var canonical = "";
    var link = document.querySelector("link[rel=canonical]");
    if (link) canonical = link.href || "";
    return JSON.stringify({
        title: document.title || "",
        lang: document.documentElement.lang || "",
        description: meta("meta[name='description']"),
        ogTitle: meta("meta[property='og:title']"),
        ogDescription: meta("meta[property='og:description']"),
        ogImage: meta("meta[property='og:image']"),
        canonical: canonical,
        favicon: (document.querySelector("link[rel*='icon']") || {}).href || ""
    });
}


// --- 0.3.6 智能表单 ---

// 登录填充：找"最像登录表单"的密码框（可见、type=password、表单内有
// 提交按钮优先），填用户名/密码，触发 input/change（React/Vue 兼容），
// 可选提交。返回结构化结果字符串。
async function __desireFillLogin({user, pass, submit}) {
    function setValue(el, value) {
        el.focus();
        el.value = value;
        el.dispatchEvent(new Event("input", { bubbles: true }));
        el.dispatchEvent(new Event("change", { bubbles: true }));
        el.blur();
    }
    var candidates = Array.prototype.slice.call(
        document.querySelectorAll("input[type=password]")).filter(function (el) {
            return el.offsetParent !== null || el.getBoundingClientRect().width > 0;
        });
    if (!candidates.length) return "No visible password field";
    var pwd = candidates[0];
    var form = pwd.closest("form");
    var userField = null;
    if (form) {
        userField = form.querySelector(
            "input[name*=user i]:not([type=password]), input[name*=email i]:not([type=password])," +
            "input[name*=login i]:not([type=password]), input[name*=account i]:not([type=password])," +
            "input[autocomplete*=username i], input[type=email], input[type=text]");
    }
    if (!userField) {
        userField = pwd.parentElement && pwd.parentElement.querySelector("input[type=text], input[type=email]");
    }
    if (userField) setValue(userField, user);
    setValue(pwd, pass);
    if (submit) {
        var btn = form && (form.querySelector("button[type=submit], input[type=submit]") ||
                           form.querySelector("button"));
        if (btn) { btn.click(); return "Filled (submitted via button)"; }
        if (form) { form.requestSubmit ? form.requestSubmit() : form.submit(); return "Filled (submitted via form)"; }
        return "Filled (no submit target found)";
    }
    return "Filled (not submitted)";
}

// 地址/联系方式模糊分类填充（0.3.6）：按 autocomplete token、name/id/
// placeholder 关键词给输入框分类，只填空字段。返回填充数。
// ⚠️ 位置签名（**不要解构**）：唯一调用方是 FormAutofillStore.fillScript
// 的页面世界 JS `__desireFillProfile(p)`（位置传参）。callAsync 的对象传参
// 约定只适用于"宿主直调"函数——迁移签名前先 grep 全部调用方（第三轮审计
// 抓到过：解构后自动填写被静默破坏）。
async function __desireFillProfile(profile) {
    var KEYS = [
        ["fname", /(^|[_-])(given-name|first.?name|fname)(|$)|^fn$/i, "gn"],
        ["lname", /(^|[_-])(family-name|last.?name|lname|surname)(|$)/i, "fn"],
        ["email", /e-?mail/i, "em"],
        ["phone", /(^|[_-])(phone|tel|mobile)(|$)/i, "ph"],
        ["org",   /(^|[_-])(organi[sz]ation|company|employer)(|$)/i, "or"],
        ["street",/(street|address-?line-?1|address$|addr)/i, "sa"],
        ["city",  /(address-?level-?2|city|town)/i, "ci"],
        ["state", /(address-?level-?1|state|province|region)/i, "st"],
        ["zip",   /(postal|zip)/i, "zc"],
        ["country",/country/i, "co"],
    ];
    function classify(el) {
        var ac = (el.getAttribute("autocomplete") || "").toLowerCase();
        var hint = ((el.name || "") + " " + (el.id || "") + " " + (el.placeholder || ""));
        for (var i = 0; i < KEYS.length; i++) {
            if (ac.indexOf(KEYS[i][0]) >= 0) return KEYS[i][2];
        }
        for (var j = 0; j < KEYS.length; j++) {
            if (KEYS[j][1].test(hint)) return KEYS[j][2];
        }
        return null;
    }
    var filled = 0;
    var fields = __desireDeepQSA("input:not([type=password]):not([type=hidden]):not([type=submit]):not([type=button]):not([type=checkbox]):not([type=radio]), textarea");
    for (var k = 0; k < fields.length; k++) {
        var el = fields[k];
        if (el.value) continue;
        if (el.offsetParent === null && el.getBoundingClientRect().width === 0) continue;
        var key = classify(el);
        if (key && profile[key]) {
            el.focus();
            el.value = profile[key];
            el.dispatchEvent(new Event("input", { bubbles: true }));
            el.dispatchEvent(new Event("change", { bubbles: true }));
            el.blur();
            filled++;
        }
    }
    return "Filled " + filled + " field(s)";
}


// 支付卡填充（v0.8.82）：只在用户从站点弹层点“Fill Card”时调用。
// 不填写 CVV（宿主根本不保存 CVV）；只填空字段，不提交表单。
async function __desireFillCard(card) {
    if (!card || !card.number) return "No card";
    var rules = [
        [/cc-number|card.?number|cardnumber|ccnum|pan/i, "number"],
        [/cc-name|card.?holder|cardholder|name.?on.?card/i, "holder"],
        [/cc-exp-month|exp.?month|expiry.?month/i, "month"],
        [/cc-exp-year|exp.?year|expiry.?year/i, "year"],
        [/cc-exp|expiry|expiration|exp.?date/i, "exp"],
    ];
    function keyOf(el) {
        var ac = (el.getAttribute("autocomplete") || "").toLowerCase();
        var hint = ((el.name || "") + " " + (el.id || "") + " " + (el.placeholder || ""));
        for (var i = 0; i < rules.length; i++) {
            if (ac.indexOf(rules[i][0].source.split("|")[0]) >= 0 || rules[i][0].test(hint)) {
                return rules[i][1];
            }
        }
        return null;
    }
    var filled = 0;
    var fields = __desireDeepQSA("input:not([type=hidden]):not([type=submit]):not([type=button]):not([type=checkbox]):not([type=radio])");
    for (var i = 0; i < fields.length; i++) {
        var el = fields[i];
        if (el.value || el.disabled || el.readOnly) continue;
        var key = keyOf(el);
        if (!key || !card[key]) continue;
        el.focus();
        el.value = card[key];
        el.dispatchEvent(new Event("input", { bubbles: true }));
        el.dispatchEvent(new Event("change", { bubbles: true }));
        el.blur();
        filled++;
    }
    return "Filled " + filled + " card field(s)";
}


// --- 0.3.7 页面批注 ---

var HL_COLORS = ["#ffe066", "#b2f2bb", "#a5d8ff", "#fcc2d7"];
var HL_TAG = "desire-hl";

function __hlWrapRange(range, colorIndex, id) {
    var mark = document.createElement("mark");
    mark.setAttribute("data-" + HL_TAG, String(colorIndex));
    if (id) mark.setAttribute("data-desire-hl-id", id);
    mark.style.backgroundColor = HL_COLORS[colorIndex] || HL_COLORS[0];
    mark.style.color = "inherit";
    try { range.surroundContents(mark); return mark; }
    catch (e) {
        // 跨元素选区：extract+insert 兜底（保文本，丢内联样式）。
        try {
            var frag = range.extractContents();
            mark.appendChild(frag);
            range.insertNode(mark);
            return mark;
        } catch (e2) { return null; }
    }
}

// 高亮上下文（前后各 40 字符）——跨节点恢复不靠"首个文本节点"。
function __hlContext(range) {
    try {
        var before = document.createRange();
        before.setStart(document.body, 0);
        before.setEnd(range.startContainer, range.startOffset);
        var pre = before.toString();
        var after = document.createRange();
        after.setStart(range.endContainer, range.endOffset);
        after.setEnd(document.body, document.body.childNodes.length);
        return { prefix: pre.slice(-40), suffix: after.toString().slice(0, 40) };
    } catch (e) { return { prefix: "", suffix: "" }; }
}

function __hlPostAction(action, id, colorIndex, note, extra) {
    try {
        var msg = { action: action, id: id || "" };
        if (colorIndex !== undefined && colorIndex !== null) msg.colorIndex = colorIndex;
        if (note !== undefined && note !== null) msg.note = note;
        if (extra) { for (var k in extra) msg[k] = extra[k]; }
        window.webkit.messageHandlers.desireHlAction.postMessage(msg);
    } catch (e) {}
}

// 包裹当前选区（色板下标），返回选中文本；失败返回空串。
// v0.9.19 ③-2：带上 id 与前后上下文，宿主把锚点补进记录。
async function __desireApplyHighlight(colorIndex, id) {
    var sel = window.getSelection();
    if (!sel || sel.isCollapsed || sel.rangeCount === 0) return "";
    var range = sel.getRangeAt(0);
    var text = sel.toString();
    if (!text.trim()) return "";
    var context = __hlContext(range);
    var mark = __hlWrapRange(range, colorIndex, id);
    if (!mark) return "";
    mark.setAttribute("data-desire-hl-note", "");
    __hlPostAction("created", id, colorIndex, null, context);
    return text;
}

function __hlTextNodes() {
    var walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null, false);
    var nodes = [];
    while (walker.nextNode()) {
        var node = walker.currentNode;
        if (!node.parentElement) continue;
        if (node.parentElement.closest("mark[data-" + HL_TAG + "]")) continue;
        nodes.push(node);
    }
    return nodes;
}

// 在文本节点串上定位 quote（prefix/suffix 优先；无上下文且多次出现 → 拒绝）。
function __hlLocate(quote, prefix, suffix, nodes) {
    if (!quote) return null;
    var full = "";
    var offsets = [];
    for (var i = 0; i < nodes.length; i++) {
        offsets.push(full.length);
        full += nodes[i].nodeValue;
    }
    var candidates = [];
    var from = 0;
    while (true) {
        var at = full.indexOf(quote, from);
        if (at < 0) break;
        candidates.push(at);
        from = at + 1;
    }
    if (!candidates.length) return null;
    function hasPrefix(at) {
        return !!prefix && at >= prefix.length && full.slice(at - prefix.length, at) === prefix;
    }
    function hasSuffix(at) {
        return !!suffix && full.slice(at + quote.length, at + quote.length + suffix.length) === suffix;
    }
    var chosen = null;
    if (prefix || suffix) {
        for (var a = 0; a < candidates.length; a++) {
            if (hasPrefix(candidates[a]) && hasSuffix(candidates[a])) { chosen = candidates[a]; break; }
        }
        if (chosen === null) {
            for (var b = 0; b < candidates.length; b++) {
                if (hasPrefix(candidates[b])) { chosen = candidates[b]; break; }
            }
        }
        if (chosen === null) {
            for (var c = 0; c < candidates.length; c++) {
                if (hasSuffix(candidates[c])) { chosen = candidates[c]; break; }
            }
        }
        if (chosen === null && candidates.length === 1) chosen = candidates[0];
    } else if (candidates.length === 1) {
        chosen = candidates[0];
    }
    if (chosen === null) return null;
    // 起点在节点边界归后一个节点，终点（开区间）归前一个节点——与
    // PageHighlightAnchorCore 同一规则；否则跨段落边界会选到前一段末尾。
    function startNodeAt(offset) {
        for (var n = 0; n < nodes.length; n++) {
            var len = nodes[n].nodeValue.length;
            if (len > 0 && offset >= offsets[n] && offset < offsets[n] + len) {
                return { node: nodes[n], offset: offset - offsets[n] };
            }
        }
        var last = nodes.length - 1;
        if (last >= 0 && offset === offsets[last] + nodes[last].nodeValue.length) {
            return { node: nodes[last], offset: nodes[last].nodeValue.length };
        }
        return null;
    }
    function endNodeAt(offset) {
        for (var n = 0; n < nodes.length; n++) {
            var len = nodes[n].nodeValue.length;
            if (offset >= offsets[n] && offset <= offsets[n] + len) {
                return { node: nodes[n], offset: offset - offsets[n] };
            }
        }
        return null;
    }
    var start = startNodeAt(chosen);
    var end = endNodeAt(chosen + quote.length);
    if (!start || !end) return null;
    var range = document.createRange();
    range.setStart(start.node, start.offset);
    range.setEnd(end.node, end.offset);
    return { range: range, prefix: full.slice(Math.max(0, chosen - 40), chosen),
             suffix: full.slice(chosen + quote.length, chosen + quote.length + 40) };
}

// Agent/桥入口：按 quote（+ 可选上下文）标一条高亮并回传锚点。
async function __desireAddHighlightFromQuote(payload) {
    try {
        var data = typeof payload === "string" ? JSON.parse(payload) : (payload || {});
        var nodes = __hlTextNodes();
        var located = __hlLocate(data.quote || "", data.prefix || "",
                                 data.suffix || "", nodes);
        if (!located) return "";
        var mark = __hlWrapRange(located.range, data.colorIndex || 0, data.id);
        if (!mark) return "";
        if (data.note) mark.setAttribute("data-desire-hl-note", data.note);
        __hlPostAction("created", data.id, data.colorIndex || 0, null, {
            prefix: data.prefix || located.prefix,
            suffix: data.suffix || located.suffix
        });
        return "ok";
    } catch (e) { return ""; }
}

// 恢复：按 quote + 上下文跨文本节点定位（v0.9.19 ③-2）。
async function __desireRestoreHighlights(list) {
    var restored = 0;
    for (var i = 0; i < list.length; i++) {
        var item = list[i] || {};
        var target = (item.text || "").trim();
        if (!target) continue;
        var colorIndex = item.colorIndex || 0;
        var id = item.id || "";
        __desireRemoveHighlight(id);
        var nodes = __hlTextNodes();
        var located = __hlLocate(target, item.prefix || "", item.suffix || "", nodes);
        if (!located) continue;
        var mark = __hlWrapRange(located.range, colorIndex, id);
        if (!mark) continue;
        mark.setAttribute("data-desire-hl-note", item.note || "");
        restored++;
    }
    return "Restored " + restored + "/" + list.length;
}

function __desireRemoveHighlight(id) {
    if (!id) return;
    var marks = document.querySelectorAll('mark[data-desire-hl-id="' + id + '"]');
    for (var i = marks.length - 1; i >= 0; i--) {
        var mark = marks[i];
        var parent = mark.parentNode;
        if (!parent) continue;
        while (mark.firstChild) parent.insertBefore(mark.firstChild, mark);
        parent.removeChild(mark);
        parent.normalize();
    }
}

function __hlHideMenu() {
    var old = document.getElementById("__desire_hl_menu");
    if (old) old.remove();
}

function __hlShowMenu(mark, x, y) {
    __hlHideMenu();
    var id = mark.getAttribute("data-desire-hl-id") || "";
    var menu = document.createElement("div");
    menu.id = "__desire_hl_menu";
    menu.style.cssText = "position:fixed;z-index:2147483647;background:#fff;color:#111;" +
        "border:1px solid #bbb;border-radius:8px;padding:6px;display:flex;gap:6px;" +
        "align-items:center;box-shadow:0 4px 16px rgba(0,0,0,.2);font:12px -apple-system";
    HL_COLORS.forEach(function(color, index) {
        var dot = document.createElement("button");
        dot.title = "Color";
        dot.style.cssText = "width:16px;height:16px;border-radius:8px;border:1px solid #999;" +
            "background:" + color + ";cursor:pointer";
        dot.onclick = function() {
            mark.style.backgroundColor = color;
            mark.setAttribute("data-" + HL_TAG, String(index));
            __hlPostAction("color", id, index);
            __hlHideMenu();
        };
        menu.appendChild(dot);
    });
    var note = document.createElement("input");
    note.placeholder = "Note";
    note.value = mark.getAttribute("data-desire-hl-note") || "";
    note.style.cssText = "width:110px;border:1px solid #ccc;border-radius:4px;padding:2px 4px";
    menu.appendChild(note);
    var save = document.createElement("button");
    save.textContent = "✓";
    save.title = "Save";
    save.onclick = function() {
        mark.setAttribute("data-desire-hl-note", note.value);
        __hlPostAction("note", id, null, note.value);
        __hlHideMenu();
    };
    menu.appendChild(save);
    var del = document.createElement("button");
    del.textContent = "✕";
    del.title = "Remove";
    del.onclick = function() {
        __desireRemoveHighlight(id);
        __hlPostAction("delete", id);
        __hlHideMenu();
    };
    menu.appendChild(del);
    document.body.appendChild(menu);
    var width = menu.offsetWidth || 320;
    menu.style.left = Math.max(8, Math.min(x, window.innerWidth - width - 8)) + "px";
    menu.style.top = Math.max(8, Math.min(y, window.innerHeight - 48)) + "px";
    setTimeout(function() {
        document.addEventListener("click", __hlHideMenu, { once: true });
    }, 0);
}

if (!window.__desireHlMenuInstalled) {
    window.__desireHlMenuInstalled = true;
    document.addEventListener("contextmenu", function(event) {
        var target = event.target;
        var mark = target && target.closest
            ? target.closest("mark[data-desire-hl-id]") : null;
        if (!mark) return;
        event.preventDefault();
        __hlShowMenu(mark, event.clientX, event.clientY);
    }, true);
}

// 收集当前页全部高亮（Agent/导出）。
async function __desireCollectHighlights() {
    var marks = document.querySelectorAll("mark[data-" + HL_TAG + "]");
    var out = [];
    for (var i = 0; i < marks.length; i++) {
        out.push({ text: marks[i].textContent, colorIndex: parseInt(marks[i].getAttribute("data-" + HL_TAG)) || 0 });
    }
    return JSON.stringify(out);
}

// 朗读/摘要用：提取「可读正文」纯文本（JSON 字符串 {title, text, truncated}）。
// 容器打分与 UserScripts/reader-content.js 同源——那边的产物是 HTML（阅读 UI
// 走页面世界 postMessage），这里是纯文本（readAloud 等工具在隔离世界直调）；
// 两个世界共享不了代码，改启发式时两边对齐。候选查询走 __desireDeepQSA
// （开放 Shadow DOM / 同源 iframe 也认）。
async function __desireReadableArticle({maxChars}) {
    maxChars = maxChars || 20000;
    function score(el) {
        if (!el || !el.tagName) return 0;
        var id = (el.id || '').toLowerCase();
        var cls = (el.className || '').toString().toLowerCase();
        var s = 0;
        if (/article|post|content|main|story|entry/.test(id) || /article|post|content|main|story|entry/.test(cls)) s += 10;
        if (/comment|sidebar|footer|header|nav|menu/.test(id) || /comment|sidebar|footer|header|nav|menu/.test(cls)) s -= 10;
        var text = el.innerText || '';
        var links = el.querySelectorAll('a').length;
        var textLen = text.replace(/\s+/g, ' ').length;
        if (textLen > 100) s += Math.min(5, Math.floor(textLen / 500));
        if (links > 0) s -= Math.min(3, Math.floor(links / 50));
        return s;
    }
    var candidates = [];
    var els = __desireDeepQSA('article, [role=main], main, .post, .article, .content, #content, #article, .entry, .post-content');
    for (var i = 0; i < els.length; i++) {
        var sc = score(els[i]);
        if (sc > 0) candidates.push({el: els[i], score: sc});
    }
    candidates.sort(function(a, b) { return b.score - a.score; });
    var best = candidates.length > 0 ? candidates[0].el : null;
    /* 回退 1：body 里的长段落拼容器 */
    if (!best || ((best.innerText || '').trim().length < 100)) {
        var container = document.createElement('div');
        __desireDeepQSA('p').forEach(function(p) {
            if ((p.innerText || '').trim().length > 20) container.appendChild(p.cloneNode(true));
        });
        if (container.children.length > 3) best = container;
    }
    /* 回退 2：整页 body */
    if (!best || ((best.innerText || '').trim().length < 50)) best = document.body;
    var text = ((best.innerText || best.textContent || '') + '')
        .replace(/[ \t]+/g, ' ')
        .replace(/\n{3,}/g, '\n\n')
        .trim();
    var truncated = false;
    if (text.length > maxChars) { text = text.slice(0, maxChars); truncated = true; }
    return JSON.stringify({title: (document.title || '').trim(), text: text, truncated: truncated});
}


// --- 选择器穿透辅助（shadow DOM `>>>` + 同源 iframe）——**单一来源**：
// 本文件向页面世界与 agentToolWorld 双世界注入，工具侧不再前置任何 helper
// 副本（第三轮审计指导 2：双份拷贝会漂移）。agentToolWorld 的这份是全部
// DPP/工具查询的依赖；页面世界的这份无人使用（保留至页面世界 dom-tools
// 注入裁剪）。---
(function(){
      if (window.__desireQueryAll) return;
      function qAll(root, sel){ return Array.prototype.slice.call(root.querySelectorAll(sel)); }
      // 同源 iframe 递归收集（跨源 contentDocument 访问抛错→跳过）。
      // 跨源 frame 需要宿主 frame API（未实装）。
      function collectDocs(doc, depth){
        var docs = [doc];
        if (depth <= 0) return docs;
        var frames = doc.querySelectorAll('iframe');
        for (var i = 0; i < frames.length; i++) {
          try {
            var d = frames[i].contentDocument;
            if (d) docs = docs.concat(collectDocs(d, depth - 1));
          } catch (e) {}
        }
        return docs;
      }
      window.__desireQueryAll = function(selector){
        var docs = collectDocs(document, 2);
        if (selector.indexOf('>>>') === -1) {
          var out = [];
          for (var d = 0; d < docs.length; d++) {
            try { out = out.concat(qAll(docs[d], selector)); } catch (e) {}
          }
          return out;
        }
        var segs = selector.split('>>>').map(function(s){ return s.trim(); });
        var cur = [];
        for (var d = 0; d < docs.length; d++) {
          try { cur = cur.concat(qAll(docs[d], segs[0])); } catch (e) {}
        }
        for (var i = 1; i < segs.length; i++) {
          var next = [];
          cur.forEach(function(el){
            if (el.shadowRoot) next = next.concat(qAll(el.shadowRoot, segs[i]));
            else if (el.contentDocument) next = next.concat(qAll(el.contentDocument, segs[i]));
          });
          cur = next;
        }
        return cur;
      };
      window.__desireQueryOne = function(el, selector){
        if (selector.indexOf('>>>') === -1) {
          try { return el.querySelector(selector); } catch (e) { return null; }
        }
        var segs = selector.split('>>>').map(function(s){ return s.trim(); });
        // 前导 '>>>' = 从 el 自己的 shadowRoot 开始（字段相对 item 的写法）
        var start = 0;
        var cur;
        if (segs[0] === '') { cur = [el]; start = 1; }
        else { cur = qAll(el, segs[0]); }
        for (var i = start; i < segs.length; i++) {
          var next = [];
          cur.forEach(function(host){
            var root = i === 0 ? host : (host.shadowRoot || host.contentDocument);
            if (root) next = next.concat(qAll(root, segs[i]));
          });
          cur = next;
        }
        return cur[0] || null;
      };
    })();

// --- Page assets / links (v0.8.100) --------------------------------------
function __desireGetPageAssets({maxItems}) {
  const out = [];
  const seen = new Set();
  function kindOf(url, initiator) {
    const u = (url || '').toLowerCase();
    if (!/^https?:/.test(u)) return null;
    if (u.match(/\.css(\?|#|$)/) || initiator === 'link') return 'styles';
    if (u.match(/\.(m?js)(\?|#|$)/) || initiator === 'script') return 'scripts';
    if (u.match(/\.(woff2?|ttf|otf|eot)(\?|#|$)/)) return 'fonts';
    if (u.match(/\.(png|jpe?g|gif|webp|svg|avif|ico)(\?|#|$)/) || initiator === 'img') return 'images';
    if (u.match(/\.(mp4|webm|m3u8|mp3|m4a|aac|ogg|wav|flac)(\?|#|$)/) ||
        initiator === 'video' || initiator === 'audio') return 'media';
    return null;
  }
  try {
    for (const entry of performance.getEntriesByType('resource')) {
      if (seen.has(entry.name)) continue;
      seen.add(entry.name);
      const kind = kindOf(entry.name, entry.initiatorType);
      if (kind) out.push({url: entry.name, kind});
    }
  } catch (_) {}
  for (const el of document.querySelectorAll('img[src], video[src], audio[src], link[rel="stylesheet"][href], script[src]')) {
    let raw = el.currentSrc || el.src || el.href;
    if (!raw || seen.has(raw)) continue;
    let abs;
    try { abs = new URL(raw, document.baseURI).href; } catch (_) { continue; }
    if (seen.has(abs)) continue;
    seen.add(abs);
    const kind = el.tagName === 'LINK' ? 'styles'
      : el.tagName === 'SCRIPT' ? 'scripts'
      : el.tagName === 'IMG' ? 'images' : 'media';
    if (/^https?:/.test(abs)) out.push({url: abs, kind});
  }
  return JSON.stringify({assets: out.slice(0, Math.max(1, maxItems || 200))});
}

function __desireGetPageLinks({maxItems}) {
  const out = [];
  const seen = new Set();
  const limit = Math.max(1, maxItems || 500);
  for (const anchor of document.querySelectorAll('a[href]')) {
    let abs;
    try { abs = new URL(anchor.href, document.baseURI).href; } catch (_) { continue; }
    if (!/^https?:/i.test(abs) || seen.has(abs)) continue;
    seen.add(abs);
    out.push(abs);
    if (out.length >= limit) break;
  }
  return JSON.stringify({links: out});
}

// --- Readable paragraphs for audio export (v0.8.100) ---------------------
function __desireGetReadableParagraphs({maxParagraphs}) {
  const root = document.querySelector('article, main, [role="main"]') || document.body;
  const out = [];
  const limit = Math.max(1, maxParagraphs || 30);
  for (const el of root.querySelectorAll('h1, h2, h3, p, li, blockquote')) {
    const text = (el.innerText || '').replace(/\s+/g, ' ').trim();
    if (!text || text.length < 2) continue;
    out.push(text);
    if (out.length >= limit) break;
  }
  return JSON.stringify({title: document.title || '', paragraphs: out});
}
