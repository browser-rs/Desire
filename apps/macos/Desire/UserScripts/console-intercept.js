// console-intercept.js
// Source: Desire/Features/Browsing/WebView.swift (BrowserState.init, consoleJS)
// Injected as: WKUserScript @ atDocumentStart, forMainFrameOnly: false
// Wraps console.{log,warn,error,info,debug} and global error/rejection events,
// forwarding each message to the `devConsole` message handler consumed by the
// DevTools console panel.
//
// SECURITY: never coerce or introspect arbitrary page values (String(obj),
// value.toString(), property reads) while logging. Anti-debug pages (e.g.
// zhipin.com) pass trap objects/functions whose toString/getters count reads
// and reload/redirect the page once inspected — a console hook that eagerly
// previews values turns a harmless console.log into a reload loop. Logging
// therefore only classifies values with `typeof` / `Array.isArray`; object
// contents are inspected lazily on explicit user expansion via
// `window.__desireConsole.describe` (data descriptors only, never getters).
(function() {
    var originalConsole = {
        log: console.log,
        warn: console.warn,
        error: console.error,
        info: console.info,
        debug: console.debug
    };
    // 对象句柄表：面板点开一个对象时按句柄回页面取属性（一层，可继续展开）。
    // 值本身留在页面里（原生侧拿不到活对象），所以有上限、FIFO 淘汰。
    var MAX_REFS = 300;
    var refs = new Map();
    var nextRef = 0;

    function registerRef(value) {
        var id = 'c' + (++nextRef);
        refs.set(id, value);
        if (refs.size > MAX_REFS) {
            refs.delete(refs.keys().next().value);
        }
        return id;
    }

    function refWorthy(value) {
        return value !== null && (typeof value === 'object' || typeof value === 'function');
    }

    /// 无副作用的对象类型标签：不读取任何属性、不调 toString/valueOf。
    function safeLabel(value) {
        if (value === null) return 'null';
        var type = typeof value;
        if (type === 'function') return 'ƒ function';
        if (type === 'object') {
            try {
                if (Array.isArray(value)) return 'Array';
            } catch (e) {}
            return 'Object';
        }
        return type;
    }

    /// 原始值的安全显示（原样展示字符串、数字等；对象只显示类型标签）。
    function safeText(value) {
        if (value === null) return 'null';
        var type = typeof value;
        if (type === 'string') return value;
        if (type === 'number' || type === 'boolean' || type === 'undefined') return String(value);
        if (type === 'bigint') return String(value) + 'n';
        if (type === 'symbol') return 'Symbol';
        return safeLabel(value);
    }

    /// 描述面板里单个属性值的短预览（不做属性读取/强制转换）。
    function safePreview(value) {
        try {
            if (value === null) return 'null';
            var type = typeof value;
            if (type === 'string') {
                return JSON.stringify(value.length > 60 ? value.slice(0, 60) + '…' : value);
            }
            if (type === 'number' || type === 'boolean' || type === 'undefined') return String(value);
            if (type === 'bigint') return String(value) + 'n';
            if (type === 'symbol') return 'Symbol';
            return safeLabel(value);
        } catch (e) { return 'Object'; }
    }

    /// 原生侧按句柄取属性（一层）：`window.__desireConsole.describe('c7')`。
    /// 只读 descriptor 的 data value（不触发 accessor getter）；DOM 元素用
    /// getAttribute 读 id/class，避开站点在 element 上定义的探测 getter。
    window.__desireConsole = {
        describe: function(ref) {
            var value = refs.get(ref);
            if (value === undefined) return JSON.stringify({ error: 'handle expired' });
            try {
                if (typeof Node !== 'undefined' && value instanceof Node) {
                    var tagName = '';
                    try { tagName = String(value.tagName || '').toLowerCase(); } catch (e) {}
                    var elementId = '', elementClass = '';
                    try { elementId = value.getAttribute('id') || ''; } catch (e) {}
                    try { elementClass = value.getAttribute('class') || ''; } catch (e) {}
                    var elementProps = [
                        { name: 'tagName', preview: tagName, ref: null },
                        { name: 'id', preview: JSON.stringify(elementId), ref: null },
                        { name: 'className', preview: JSON.stringify(elementClass), ref: null }
                    ];
                    try {
                        elementProps.push({ name: 'childElementCount', preview: String(value.childElementCount), ref: null });
                    } catch (e) {}
                    try {
                        var text = String(value.textContent || '').trim().slice(0, 80);
                        elementProps.push({ name: 'textContent', preview: safePreview(text), ref: null });
                    } catch (e) {}
                    try {
                        Array.prototype.slice.call(value.attributes).forEach(function(attr) {
                            elementProps.push({ name: '@' + attr.name, preview: JSON.stringify(attr.value), ref: null });
                        });
                    } catch (e) {}
                    try {
                        Array.prototype.slice.call(value.children, 0, 10).forEach(function(child, index) {
                            elementProps.push({ name: '[' + index + ']', preview: safeLabel(child), ref: registerRef(child) });
                        });
                    } catch (e) {}
                    return JSON.stringify({
                        ctor: tagName || 'element',
                        preview: safeLabel(value),
                        props: elementProps
                    });
                }
                var props = [];
                try {
                    Object.getOwnPropertyNames(value).slice(0, 100).forEach(function(key) {
                        var desc;
                        try { desc = Object.getOwnPropertyDescriptor(value, key); } catch (e) { return; }
                        if (!desc) return;
                        if ('value' in desc) {
                            props.push({
                                name: key,
                                preview: safePreview(desc.value),
                                ref: refWorthy(desc.value) ? registerRef(desc.value) : null
                            });
                        } else {
                            props.push({ name: key, preview: '[getter]', ref: null });
                        }
                    });
                } catch (e) {}
                return JSON.stringify({
                    ctor: safeLabel(value),
                    preview: safeLabel(value),
                    props: props
                });
            } catch (e) {
                return JSON.stringify({ error: 'describe failed' });
            }
        }
    };

    function sendToDevTools(level, args) {
        try {
            var parts = [];
            var texts = [];
            Array.prototype.slice.call(args).forEach(function(arg) {
                if (refWorthy(arg)) {
                    var preview = safeLabel(arg);
                    parts.push({ type: 'object', ref: registerRef(arg), preview: preview });
                    texts.push(preview);
                } else {
                    var text = safeText(arg);
                    parts.push({ type: 'text', text: text });
                    texts.push(text);
                }
            });
            var message = texts.join(' ');
            var stack = new Error().stack;
            var line = null, col = null, url = null;
            if (stack) {
                // 取第一帧里的 `…/file.js:行:列`，尾部坐标按**最后**两个冒号拆。
                // （曾经写成按第一个冒号切，于是每个 https 页面的来源都退化成
                // 协议名 "https"——面板的来源列全页显示 "https"。）
                var frame = stack.match(/https?:\/\/[^\s)]+:\d+:\d+/) || stack.match(/https?:\/\/[^\s)]+/);
                if (frame) {
                    var frameText = frame[0];
                    var tail = frameText.match(/:(\d+):(\d+)$/);
                    if (tail) {
                        line = parseInt(tail[1], 10);
                        col = parseInt(tail[2], 10);
                        frameText = frameText.slice(0, frameText.length - tail[0].length);
                    }
                    // 行内脚本/扩展页的来源是 about:blank 之类，不可用时保持 null。
                    url = /^https?:/.test(frameText) ? frameText : null;
                }
            }
            window.webkit.messageHandlers.devConsole.postMessage({
                level: level,
                message: message,
                parts: parts,
                url: url,
                line: line,
                column: col
            });
        } catch(e) {}
    }

    function wrapMethod(level, original) {
        if (typeof original !== 'function') return original;
        var wrapped = function() {
            sendToDevTools(level, arguments);
            return original.apply(console, arguments);
        };
        try { Object.defineProperty(wrapped, 'name', { value: original.name }); } catch (e) {}
        try { Object.defineProperty(wrapped, 'length', { value: original.length }); } catch (e) {}
        try {
            Object.defineProperty(wrapped, 'toString', {
                value: Function.prototype.toString.bind(original)
            });
        } catch (e) {}
        return wrapped;
    }
    console.log = wrapMethod('log', originalConsole.log);
    console.warn = wrapMethod('warn', originalConsole.warn);
    console.error = wrapMethod('error', originalConsole.error);
    console.info = wrapMethod('info', originalConsole.info);
    console.debug = wrapMethod('debug', originalConsole.debug);

    /// 从 Error.stack 提取 {url,line,column} 的首帧（未捕获异常路径专用）。
    function sourcePayload(message, stack) {
        var url = null, line = null, col = null;
        if (typeof stack === 'string') {
            var frame = stack.match(/https?:\/\/[^\s)]+:\d+:\d+/) || stack.match(/https?:\/\/[^\s)]+/);
            if (frame) {
                var text = frame[0];
                var tail = text.match(/:(\d+):(\d+)$/);
                if (tail) {
                    line = parseInt(tail[1], 10);
                    col = parseInt(tail[2], 10);
                    text = text.slice(0, text.length - tail[0].length);
                }
                url = /^https?:/.test(text) ? text : null;
            }
        }
        return { level: 'error', message: message,
                 parts: [{ type: 'text', text: message }],
                 url: url, line: line, column: col };
    }

    // 未捕获的 Promise 拒绝（v8 二轮）：只通过 descriptor 读 Error 的 data
    // message/stack，不触发恶意 getter。
    window.addEventListener('unhandledrejection', function(e) {
        try {
            var reason = e.reason;
            var message = 'Unhandled rejection: ' + safeText(reason);
            var stack = null;
            if (reason !== null && typeof reason === 'object') {
                try {
                    var messageDesc = Object.getOwnPropertyDescriptor(reason, 'message');
                    if (messageDesc && typeof messageDesc.value === 'string' && messageDesc.value) {
                        message = 'Unhandled rejection: ' + messageDesc.value;
                    }
                } catch (err) {}
                try {
                    var stackDesc = Object.getOwnPropertyDescriptor(reason, 'stack');
                    if (stackDesc && typeof stackDesc.value === 'string') stack = stackDesc.value;
                } catch (err) {}
            }
            window.webkit.messageHandlers.devConsole.postMessage(sourcePayload(message, stack));
        } catch (err) {}
    });

    // window error 事件：带事件自带的 filename/lineno/colno（比 stack 解析
    // 准确）；资源加载错误（无 message）跳过——网络面板已记录。
    window.addEventListener('error', function(e) {
        try {
            if (e.message && e.filename) {
                window.webkit.messageHandlers.devConsole.postMessage({
                    level: 'error',
                    message: e.message,
                    parts: [{ type: 'text', text: e.message }],
                    url: e.filename,
                    line: e.lineno,
                    column: e.colno
                });
            } else if (e.message) {
                sendToDevTools('error', [e.message]);
            }
        } catch (err) {}
    });
})();
