#!/usr/bin/env python3
"""console-intercept 防反调试陷阱 E2E（2026-12-22）。

复现 Boss 直聘类页面：把带有毒 getter/toString 的对象与函数传给 console.log，
旧拦截器为了做对象预览会读取属性/强制转换，触发站点检测脚本反复刷新页面。
现在日志路径不得触碰对象内部：页面不得被重载，getter/toString 计数保持 0，
字符串/原始值/对象占位都仍进入 /console。

用法：python3 tests/console-trap-safety-e2e.py
前置：封闭实例（bash tests/run-targeted.sh console-trap-safety）。
"""
import http.server
import json
import pathlib
import sys
import threading
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []

PAGE = r"""<!doctype html><html><head><meta charset="utf-8"><title>Console Trap Fixture</title></head>
<body><h1>trap</h1><script>
sessionStorage.setItem('trapBoot', String((parseInt(sessionStorage.getItem('trapBoot') || '0', 10)) + 1));
window.__trap = { gets: 0, strings: 0, violated: 0 };
window.__consoleNative = console.log.name === 'log' && console.log.toString().indexOf('[native code]') >= 0;
function fireTrap() {
  if (window.__trap.gets + window.__trap.strings >= 2) {
    window.__trap.violated = 1;
    window.location.href = '/violated';
  }
}
var trapObject = {};
['nodeType','tagName','id','className','classList','length','name','message','stack','constructor','valueOf'].forEach(function(key) {
  Object.defineProperty(trapObject, key, {
    configurable: true, enumerable: true,
    get: function() { window.__trap.gets += 1; fireTrap(); return undefined; }
  });
});
Object.defineProperty(trapObject, 'toString', {
  configurable: true,
  get: function() { window.__trap.gets += 1; fireTrap(); return undefined; }
});
function trapFn() {}
Object.defineProperty(trapFn, 'toString', {
  configurable: true,
  value: function() { window.__trap.strings += 1; fireTrap(); return 'TRAP-STRING'; }
});
console.log('console-trap-e2e', trapObject);
console.warn('console-trap-fn', trapFn);
console.log('console-trap-plain', { plain: 1 });
console.log('console-trap-prims', 42, true, null);
</script></body></html>"""


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:500]}"), flush=True)


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        if self.path.startswith("/violated"):
            body = b"<!doctype html><title>VIOLATED</title>trap fired"
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        body = PAGE.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def wait_until(fn, timeout=12, interval=0.2):
    end = time.time() + timeout
    value = None
    while time.time() < end:
        try:
            value = fn()
            if value:
                return value
        except Exception:
            pass
        time.sleep(interval)
    return value


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例")
        return 2
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    port = server.server_address[1]
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = f"http://127.0.0.1:{port}/trap"
    try:
        nav = call("POST", "/navigate", {"url": url})
        ok("打开陷阱页面", nav.get("ok") is True or "error" not in nav, nav)

        def console_rows():
            rows = call("GET", "/console?count=80").get("messages") or []
            texts = [r.get("message", "") for r in rows]
            return texts if any("console-trap-e2e" in t for t in texts) else None

        texts = wait_until(console_rows, 15)
        ok("日志进入 DevTools 控制台缓存", texts is not None)
        texts = texts or []
        ok("字符串+对象消息用安全占位",
           any(t == "console-trap-e2e Object" for t in texts), texts[:20])
        ok("函数消息用安全占位",
           any(t == "console-trap-fn ƒ function" for t in texts), texts[:20])
        ok("普通对象仍记录日志",
           any(t == "console-trap-plain Object" for t in texts), texts[:20])
        ok("原始值消息原样保留",
           any(t == "console-trap-prims 42 true null" for t in texts), texts[:20])
        ok("日志不泄露陷阱 toString 结果",
           not any("TRAP-STRING" in t for t in texts), texts[:20])

        time.sleep(1.0)
        raw = call("POST", "/execute", {"js": """JSON.stringify({
            gets: window.__trap.gets,
            strings: window.__trap.strings,
            violated: window.__trap.violated,
            boot: sessionStorage.getItem('trapBoot'),
            path: location.pathname,
            native: window.__consoleNative
        })"""})
        state = json.loads(raw.get("result") or "{}")
        ok("页面未被陷阱重载（boot=1 / path=/trap）",
           state.get("boot") == "1" and state.get("path") == "/trap", state)
        ok("日志路径未触发陷阱 getter/toString",
           state.get("gets") == 0 and state.get("strings") == 0
           and state.get("violated") == 0, state)
        ok("console 包装保持 native 外观", state.get("native") is True, state)
    finally:
        server.shutdown()
        server.server_close()
    failed = [label for label, passed in checks if not passed]
    print(f"\nconsole-trap-safety E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
