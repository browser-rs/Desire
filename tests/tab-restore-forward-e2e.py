#!/usr/bin/env python3
"""挂起恢复落点与前进历史 E2E（v0.9.20 ①-1）。

病根（2026-12-12 实测）：挂起时 `loadHTMLString("")` **不新增历史项**（挂起前后
`history.length` 不变），`backForwardList.backList.last` 是**上一页**。v0.9.19 的
`TabRestorePolicy` 用 `equivalent()`（忽略 query/fragment）判回退项——用户停在
`?n=B`、上一页是 `?n=A`（同 scheme/host/path）时会 `go(to:)` 回**上一页**：恢复后
落在 A。现在 `.backItem` 只认完全相等的回退项，其余走 URL 重载。

覆盖（两套夹具，各 5 轮）：
  1) query 变体（同路径、仅 query 不同）：每轮恢复都必须落在 `?n=B`（改前落 A）；
  2) 不同路径：每轮恢复都必须落在 `b.html`；
  3) 恢复后前进一次不落到空白页；崩溃总数不增长、`restoreKills == 0`。

用法：python3 tests/tab-restore-forward-e2e.py [--cycles 5]
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import argparse
import http.server
import json
import pathlib
import sys
import threading
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
PORT = 8921
MARKER = "restore-forward-spike"
PAGE = """<!doctype html><html><head><meta charset="utf-8">
<title>restore-forward-spike</title></head><body>
<h1>restore-forward-spike</h1><div id="out"></div>
<script>
var box = document.getElementById('out');
for (var i = 0; i < 120; i++) {
  var p = document.createElement('p');
  p.textContent = 'line ' + i + ' ' + new Array(30).join('x');
  box.appendChild(p);
}
</script></body></html>
"""
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def try_call(method, path, body=None):
    try:
        return call(method, path, body)
    except Exception as error:  # noqa: BLE001
        return {"error": str(error)}


def wait(pred, timeout=30.0, step=0.2):
    end = time.time() + timeout
    while time.time() < end:
        try:
            value = pred()
        except Exception:  # noqa: BLE001
            value = None
        if value:
            return value
        time.sleep(step)
    return None


def tab(index=0):
    tabs = call("GET", "/state").get("tabs") or []
    return tabs[index] if len(tabs) > index else None


def diag():
    return call("GET", "/diag/browser")


def js(script):
    return try_call("POST", "/execute", {"js": script, "index": 0}).get("result")


def href():
    return str(js("location.href") or "")


def loaded(probe):
    return ((tab(0) or {}).get("domNodes") or 0) > 50 and probe in href()


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_GET(self):
        body = PAGE.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def scenario(base, name, url_a, url_b, probe, cycles):
    before = diag()
    restore_ok = 0
    call("POST", "/switch-tab", {"index": 0})
    call("POST", "/navigate", {"url": url_a, "index": 0})
    ok(f"[{name}] 夹具页 A 加载",
       wait(lambda: (tab(0) or {}).get("title") == MARKER
            and ((tab(0) or {}).get("domNodes") or 0) > 50, 45), str(tab(0)))
    call("POST", "/navigate", {"url": url_b, "index": 0})
    ok(f"[{name}] 导航到 B", wait(lambda: probe in href(), 30), href())
    print(f"  [obs:{name}] 准备完成：history.length={js('history.length')} href={href()}")
    if len(call("GET", "/state").get("tabs") or []) < 2:
        call("POST", "/new-tab", {})
    call("POST", "/switch-tab", {"index": 1})

    for cycle in range(1, cycles + 1):
        call("POST", "/switch-tab", {"index": 0})
        wait(lambda: loaded(probe), 20)
        call("POST", "/switch-tab", {"index": 1})
        suspended = try_call("POST", "/tabs/suspend", {"index": 0, "action": "suspend"})
        if cycle == 1:
            ok(f"[{name}] 挂起活视图", suspended.get("hasLiveWebView") is True, str(suspended))
            time.sleep(0.5)
            print(f"  [obs:{name}] 挂起后：url={(tab(0) or {}).get('url')} "
                  f"history.length={js('history.length')}")
        call("POST", "/switch-tab", {"index": 0})
        if wait(lambda: loaded(probe), 30):
            restore_ok += 1
        else:
            ok(f"[{name}] 第 {cycle} 轮恢复落点错误", False,
               f"期望含 {probe}，实际 {href() or (tab(0) or {}).get('url')}")
        call("POST", "/switch-tab", {"index": 1})
    ok(f"[{name}] {cycles} 轮恢复都在挂起页", restore_ok == cycles, f"{restore_ok}/{cycles}")

    call("POST", "/switch-tab", {"index": 0})
    wait(lambda: loaded(probe), 20)
    js("history.forward()")
    time.sleep(1.5)
    landing = href()
    ok(f"[{name}] 前进不落到空白页", "about:blank" not in landing and bool(landing), landing)

    after = diag()
    ok(f"[{name}] 崩溃总数不增长", after.get("totalCrashes") == before.get("totalCrashes"),
       f"{before.get('totalCrashes')} -> {after.get('totalCrashes')}")
    ok(f"[{name}] restoreKills 为 0", (after.get("restoreKills") or 0) == 0,
       str(after.get("restoreKills")))
    recent = [row.get("url") or "" for row in after.get("recent") or []]
    ok(f"[{name}] 崩溃列表没有夹具页",
       not any("p.html" in u or "a.html" in u or "b.html" in u for u in recent),
       str(recent[:3]))


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--cycles", type=int, default=5)
    args = parser.parse_args()

    guard_single_dev_instance()
    server = http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{PORT}"
    try:
        scenario(base, "query", base + "/p.html?n=A", base + "/p.html?n=B", "?n=B", args.cycles)
        scenario(base, "paths", base + "/a.html", base + "/b.html", "/b.html", args.cycles)
    finally:
        for index in range(len(call("GET", "/state").get("tabs") or []) - 1, 0, -1):
            try_call("POST", "/close-tab", {"index": index})
        try_call("POST", "/switch-tab", {"index": 0})
        server.shutdown()
        server.server_close()

    failed = [label for label, passed in checks if not passed]
    print(f"\n挂起恢复落点 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
