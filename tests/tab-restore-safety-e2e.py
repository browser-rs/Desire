#!/usr/bin/env python3
"""挂起标签恢复安全性 E2E（v0.9.19 ①-1 旗舰）。

回归的病根：切回挂起标签时把 `interactionState` 回灌给**同一个被清空的
webview**，WebKit 的 UI 进程会把恢复途中一条
`WebPageProxy_DidSameDocumentNavigationForFrameViaJS` 判为无效 IPC 并终止
内容进程（正式版 7 天 25 份 ExcUserFault 报告）。修复后：活视图改走它自己
的回退项（`go(to:)`）或 URL 重载，只有新视图（懒建首建 / 骨架重建 /
启动恢复）才回灌 interactionState。

本用例断言：
- 30 轮「挂起 → 恢复」全部把页面恢复回来，`/diag/browser` 的
  totalCrashes 不增长、restoreKills 为 0；
- 恢复保留滚动位置；
- 骨架重建（真实内存压力链）之后的路由同样不崩；
- 遍历/渲染路径不创建懒建 webview（unexpected 计数不增长）；
- 桥拒绝挂起选中的标签。

用法：python3 tests/tab-restore-safety-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import http.server
import json
import pathlib
import sys
import tempfile
import threading
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
PORT = 8916
CYCLES = 30
REBUILD_CYCLES = 3
PAGE = """<!doctype html><html><head><meta charset="utf-8">
<title>restore-spike</title></head><body>
<h1>restore-spike</h1><div id="out"></div>
<script>
window.__marker = 0;
window.__spikeLoadedAt = Date.now();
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


def try_call(method, path, body=None, timeout=120):
    try:
        return call(method, path, body, timeout)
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


def tab(index):
    tabs = call("GET", "/state").get("tabs") or []
    return tabs[index] if len(tabs) > index else None


def diag():
    return call("GET", "/diag/browser")


def rebuilds():
    startup = call("GET", "/diag/startup")
    return ((startup.get("lazyWebViews") or {}).get("skeletonRebuilds"))


def lazy_unexpected():
    startup = call("GET", "/diag/startup")
    return ((startup.get("lazyWebViews") or {}).get("unexpected"))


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


def prepare(url):
    call("POST", "/switch-tab", {"index": 0})
    call("POST", "/navigate", {"url": url, "index": 0})
    # 标题是导航时的乐观值，不能当加载完成判据：等 DOM 节点数起来。
    loaded = wait(lambda: ((tab(0) or {}).get("title") == "restore-spike"
                           and ((tab(0) or {}).get("domNodes") or 0) > 50), 45)
    ok("夹具页加载", loaded, str(tab(0)))
    if len(call("GET", "/state").get("tabs") or []) < 2:
        call("POST", "/new-tab", {})
    call("POST", "/switch-tab", {"index": 1})


def loaded_since(stamp, require_new=True):
    """页面已是一份**新**文档且加载完成：标题/URL 都是导航意图，不能当
    加载完成判据；用页面自己写的加载时间戳区分新旧文档（恢复期间 webview
    停在 about:blank）。`require_new=False` 用于"当前文档已就绪"（同一份
    文档即可）。"""
    def predicate():
        state = tab(0) or {}
        if state.get("suspended") or "page.html" not in (state.get("url") or ""):
            return False
        if (state.get("domNodes") or 0) <= 50:
            return False
        value = try_call("POST", "/execute",
                         {"js": "window.__spikeLoadedAt || 0", "index": 0}).get("result")
        if not isinstance(value, (int, float)):
            return False
        return value > stamp if require_new else value >= stamp
    return predicate


def stamp_now():
    value = try_call("POST", "/execute",
                     {"js": "window.__spikeLoadedAt || 0", "index": 0}).get("result")
    return value if isinstance(value, (int, float)) else 0


def main() -> int:
    guard_single_dev_instance()
    data_dir = instance_data_dir()
    ok("封闭实例（--data-dir）", bool(data_dir))
    if not data_dir:
        print("\n✗ 需要封闭实例：tools/launch-hermetic.sh --fresh")
        return 2

    workdir = tempfile.mkdtemp(prefix="desire-restore-")
    path = pathlib.Path(workdir) / "page.html"
    path.write_text(PAGE, encoding="utf-8")
    server = http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    fixture_url = f"http://127.0.0.1:{PORT}/page.html"

    before = diag()
    unexpected_before = lazy_unexpected()
    restore_ok = 0
    scroll_ok = 0
    rebuild_ok = 0
    stamp = 0

    try:
        prepare(fixture_url)

        # 拒绝挂起选中的标签（会 blank 掉可见页面）。
        refused = try_call("POST", "/tabs/suspend", {"index": 1, "action": "suspend"})
        ok("拒绝挂起选中标签", bool(refused.get("error")), str(refused))

        for cycle in range(1, CYCLES + 1):
            call("POST", "/switch-tab", {"index": 0})
            wait(loaded_since(stamp, require_new=False), 20)
            try_call("POST", "/execute",
                     {"js": "window.scrollTo(0, 600); window.__marker = 7; 'ok'", "index": 0})
            # 页面侧滚动上报是 600ms 防抖（scroll-memory.js）：等宿主的
            # lastScrollY 真收到 600 再挂起，否则 capture 记下的是 0。
            wait(lambda: ((tab(0) or {}).get("scrollY") or 0) >= 500, 5)
            call("POST", "/switch-tab", {"index": 1})
            suspended = try_call("POST", "/tabs/suspend", {"index": 0, "action": "suspend"})
            if cycle == 1:
                ok("挂起活视图（响应带 hasLiveWebView）",
                   suspended.get("suspended") is True and suspended.get("hasLiveWebView") is True,
                   str(suspended))
            call("POST", "/switch-tab", {"index": 0})
            restored = wait(loaded_since(stamp), 30)
            if restored:
                restore_ok += 1
            else:
                ok(f"第 {cycle} 轮恢复失败", False, str(tab(0)))
            if cycle == 1 and restored:
                time.sleep(0.5)
                y = try_call("POST", "/execute", {"js": "window.scrollY", "index": 0}).get("result")
                if isinstance(y, (int, float)) and abs(y - 600) <= 80:
                    scroll_ok += 1
                ok("恢复保留滚动位置", scroll_ok == 1, f"scrollY={y}")
            stamp = stamp_now()
            call("POST", "/switch-tab", {"index": 1})
        ok(f"{CYCLES} 轮挂起→恢复全部回到原页面", restore_ok == CYCLES,
           f"{restore_ok}/{CYCLES}")

        # 骨架重建路径（真实内存压力链 → 新 webview 回灌 interactionState）。
        base_rebuilds = rebuilds()
        for cycle in range(1, REBUILD_CYCLES + 1):
            call("POST", "/switch-tab", {"index": 0})
            wait(loaded_since(0), 20)
            stamp = stamp_now()
            try_call("POST", "/execute", {"js": "window.scrollTo(0, 300); 'ok'", "index": 0})
            call("POST", "/switch-tab", {"index": 1})
            call("POST", "/tabs/suspend", {"index": 0, "action": "suspend"})
            mark = rebuilds()
            try_call("POST", "/diag/memory-pressure", {"level": "critical"})
            wait(lambda: rebuilds() > mark, 10)
            call("POST", "/switch-tab", {"index": 0})
            if wait(loaded_since(stamp), 40):
                rebuild_ok += 1
            else:
                ok(f"第 {cycle} 轮骨架重建恢复失败", False, str(tab(0)))
            call("POST", "/switch-tab", {"index": 1})
        ok("骨架重建后恢复成功", rebuild_ok == REBUILD_CYCLES, f"{rebuild_ok}/{REBUILD_CYCLES}")
        ok("骨架重建计数可见且增长",
           isinstance(base_rebuilds, int) and rebuilds() - base_rebuilds >= REBUILD_CYCLES,
           f"{base_rebuilds} -> {rebuilds()}")

        after = diag()
        ok("崩溃总数不增长", after.get("totalCrashes") == before.get("totalCrashes"),
           f"{before.get('totalCrashes')} -> {after.get('totalCrashes')}")
        ok("restoreKills 为 0", (after.get("restoreKills") or 0) == 0, str(after.get("restoreKills")))
        recent_urls = [row.get("url") or "" for row in after.get("recent") or []]
        ok("崩溃列表没有夹具页", not any("page.html" in url for url in recent_urls),
           str(recent_urls[:3]))
        ok("渲染/遍历路径不创建懒建 webview",
           lazy_unexpected() == unexpected_before,
           f"{unexpected_before} -> {lazy_unexpected()}")
    finally:
        for index in range(len(call("GET", "/state").get("tabs") or []) - 1, 0, -1):
            try_call("POST", "/close-tab", {"index": index})
        try_call("POST", "/switch-tab", {"index": 0})
        server.shutdown()
        server.server_close()

    failed = [label for label, passed in checks if not passed]
    print(f"\n挂起恢复安全 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
