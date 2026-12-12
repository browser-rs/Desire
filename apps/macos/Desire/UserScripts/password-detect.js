// password-detect.js
// Source: Desire/Features/Browsing/WebView.swift (BrowserState.init, passwordJS)
// Injected as: WKUserScript @ atDocumentEnd, forMainFrameOnly: false
// Detects login forms, notifies Swift of the username field name
// (`passwordDetect`), and on submit asks Swift to prompt to save credentials
// (`passwordSave`). The actual autofill happens in Swift (it injects a
// separate, templated JS snippet using the stored username/password).
(function() {
    // 字段识别容错（v0.8.8 基础件 4）：autocomplete → name/id 关键词 →
    // placeholder → 相邻 label 文本，逐档打分取最高；scope 兜底 div 登录
    // 布局（不少站点登录框不在 <form> 里，此前完全不触发检测）。
    function scoreUsernameField(el) {
        var s = 0;
        var ac = (el.getAttribute('autocomplete') || '').toLowerCase();
        if (ac === 'username' || ac === 'email') s += 8;
        var key = (el.name + ' ' + (el.id || '')).toLowerCase();
        if (/user|email|login|mail|account|phone|mobile/.test(key)) s += 4;
        var ph = (el.getAttribute('placeholder') || '').toLowerCase();
        if (/user|email|login|mail|account|手机|邮箱|账号|用户/.test(ph)) s += 2;
        var lb = el.labels && el.labels[0] ? el.labels[0].textContent.toLowerCase() : '';
        if (/user|email|login|mail|account|手机|邮箱|账号|用户/.test(lb)) s += 2;
        // aria-label / tel（v0.8.56 批 4）：无 label 元素的手写布局与
        // "手机号即账号"的登录框此前识别不到。
        var aria = (el.getAttribute('aria-label') || '').toLowerCase();
        if (/user|email|login|mail|account|phone|mobile|手机|邮箱|账号|用户/.test(aria)) s += 2;
        var type = (el.getAttribute('type') || 'text').toLowerCase();
        if (type === 'email') s += 2;
        if (type === 'tel') s += 2;
        return s;
    }
    function pickUsername(scope, pwd) {
        var best = null, bestScore = -1;
        var fields = scope.querySelectorAll(
            'input:not([type=password]):not([type=hidden]):not([type=submit]):not([type=button]):not([type=checkbox]):not([type=radio])');
        for (var i = 0; i < fields.length; i++) {
            var f = fields[i];
            // 只取密码框之前的可见文本框（登录布局里账号在前；跳过被藏起来的字段）。
            if (pwd.compareDocumentPosition(f) & Node.DOCUMENT_POSITION_FOLLOWING) continue;
            if (!(f.offsetWidth || f.offsetHeight || f.getClientRects().length)) continue;
            var sc = scoreUsernameField(f);
            if (sc > bestScore) { bestScore = sc; best = f; }
        }
        return best;
    }
    function detectPasswordForm() {
        var pwd = document.querySelector('input[type=password]');
        if (!pwd) return;
        var form = pwd.closest('form');
        // div 登录布局兜底：无 form 时退到最近块容器；再退 document。
        var scope = form || pwd.closest('div,section') || document;
        var username = pickUsername(scope, pwd);
        return { form: form, pwd: pwd, username: username };
    }
    /* Auto-fill detection */
    function detectLoginForm() {
        var r = detectPasswordForm();
        if (!r || !r.username) return;
        window.webkit.messageHandlers.passwordDetect.postMessage({
            username: r.username.name || r.username.id || 'username'
        });
    }
    /* 填充同源（v0.8.56 批 4）：把打分选字段暴露给 fill 侧（PasswordFillBar
     * 的注入片段调用）——此前 fill 用固定 selector 取"第一个 text input"，
     * autocomplete="username" 不认、搜索框可能被误填，与检测端不同源。 */
    window.__desirePickUsername = function(scope, pwd) {
        try { return pickUsername(scope || document, pwd); } catch (e) { return null; }
    };
    /* 密码框选择（v0.9.19 F1）：改密表单有三个密码框（当前/新/确认），旧实现
     * 取第一个 = 当前密码，提交后要么被当成"密码没变"、要么提示保存旧密码。
     * 优先 autocomplete="new-password"；否则取**最后一个非空**密码框（确认框
     * 在最后、值就是新密码）；都不满足才退回第一个。 */
    function pickPassword(scope) {
        var fields = scope.querySelectorAll('input[type=password]');
        if (!fields.length) return null;
        var newField = null, lastFilled = null;
        for (var i = 0; i < fields.length; i++) {
            var f = fields[i];
            var ac = (f.getAttribute('autocomplete') || '').toLowerCase();
            if (ac === 'current-password') continue;
            if (ac === 'new-password') { newField = f; continue; }
            if (f.value) lastFilled = f;
        }
        return newField || lastFilled || fields[0];
    }
    var lastPostedKey = '', lastPostedAt = 0;
    function postSavePrompt(scope) {
        var pwd = pickPassword(scope);
        if (!pwd || !pwd.value) return;
        var username = pickUsername(scope, pwd);
        var userVal = username ? username.value : '';
        var key = userVal + '\u0000' + pwd.value;
        var now = Date.now();
        // submit 与点击两条路可能先后触发：1.5s 内同一组值只提示一次。
        if (key === lastPostedKey && now - lastPostedAt < 1500) return;
        lastPostedKey = key;
        lastPostedAt = now;
        // P1：值在 submit 时已捕获——立即 post（原 500ms 定时器在快速登录时
        // 随旧文档一起销毁，保存提示时灵时不灵）。
        window.webkit.messageHandlers.passwordSave.postMessage({
            username: userVal,
            password: pwd.value,
            // 提交**发起页**的 origin：submit 会触发导航，Swift 收到消息时
            // 读 webView.url 已是新页——凭据会被记到别的域名下。
            origin: location.origin
        });
    }
    /* Save-prompt：submit 同步捕获一次，再排一拍补一次（有的框架在自己
     * submit 处理器里才把确认框填好）；点击提交（Safari 自动填/框架
     * preventDefault 路径不派发 submit）由 click 监听兜底。 */
    document.addEventListener('submit', function(e) {
        var form = e.target;
        if (!form) return;
        postSavePrompt(form);
        setTimeout(function() { postSavePrompt(form); }, 0);
    }, true);
    document.addEventListener('click', function(e) {
        if (!e.target || !e.target.closest) return;
        var btn = e.target.closest('button[type=submit], input[type=submit]');
        if (!btn) return;
        var form = btn.closest('form');
        var scope = form || btn.closest('div,section') || document;
        setTimeout(function() { postSavePrompt(scope); }, 50);
    }, true);
    /* OTP 检测（0.3.6）：验证码输入框出现时通知宿主弹提示条。 */
    function detectOTPField() {
        var el = document.querySelector(
            "input[autocomplete=one-time-code], input[name*=otp i], input[id*=otp i]," +
            "input[name*=onetime i], input[autocomplete*=one-time-code]");
        if (el) {
            window.webkit.messageHandlers.otpDetect.postMessage({
                field: el.name || el.id || "verification code"
            });
            return;
        }
        setTimeout(detectOTPField, 1500);
    }
    document.addEventListener('DOMContentLoaded', function() {
        detectLoginForm();
        detectOTPField();
    });
    setTimeout(detectLoginForm, 1000);
    setTimeout(detectOTPField, 1200);
})();
