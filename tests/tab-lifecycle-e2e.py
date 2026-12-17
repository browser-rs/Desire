#!/usr/bin/env python3
"""标签生命周期只读状态 E2E（v0.9.33 B-01）。

覆盖：
- 多标签/挂起/激活：/tabs/lifecycle 顺序、id、状态与计数守恒；
- 读取报告前后 lazyWebViews.unexpected / skeletonRebuilds 不增（零意外懒建）；
- 挂起页 waitingActivation/waitingNewTab、激活后 active；
- 退出同 dataDir 重启（只重启开发实例）看到恢复标签等待激活且不触发懒建；
- tablifecycle 离屏快照。

用法：python3 tests/tab-lifecycle-e2e.py（bash tests/run-targeted.sh tab-lifecycle）
前置：封闭实例（run-targeted 启动）；不占前台。
"""
import http.server
import json
import pathlib
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parents[1]
BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
skipped = []

PAGE = """<!doctype html><html><head><meta charset="utf-8">
<title>lifecycle-fixture</title></head><body><h1 id="h">Lifecycle</h1>
<p>lifecycle fixture page</p></body></html>"""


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


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"))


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


def wait(pred, timeout=30.0, interval=0.2):
    end = time.time() + timeout
    while time.time() < end:
        try:
            val = pred()
        except Exception:
            val = None
        if val:
            return val
        time.sleep(interval)
    return None


def bridge_up(timeout=2):
    try:
        call("GET", "/state", timeout=timeout)
        return True
    except Exception:
        return False


def lazy_diag():
    d = call("GET", "/diag/startup")
    lw = d.get("lazyWebViews") or {}
    return int(lw.get("unexpected") or 0), int(lw.get("skeletonRebuilds") or 0)


def lifecycle():
    return call("GET", "/tabs/lifecycle")


def tab_row(index):
    tabs = call("GET", "/state").get("tabs") or []
    return tabs[index] if len(tabs) > index else {}


def close_extra_tabs(keep=1):
    while len(call("GET", "/state").get("tabs") or []) > keep:
        n = len(call("GET", "/state").get("tabs") or [])
        call("POST", "/close-tab", {"index": n - 1})


def relaunch(data_dir):
    try:
        call("POST", "/app/quit", {}, timeout=10)
    except Exception:
        pass
    deadline = time.time() + 20
    while time.time() < deadline and bridge_up(timeout=1):
        time.sleep(0.3)
    if bridge_up(timeout=1):
        return False
    subprocess.run([str(ROOT / "tools" / "launch-hermetic.sh"), data_dir],
                   check=True, capture_output=True)
    deadline = time.time() + 45
    while time.time() < deadline:
        if bridge_up(timeout=1):
            return True
        time.sleep(0.4)
    return False


def main() -> int:
    guard_single_dev_instance()
    data_dir = instance_data_dir()
    if not data_dir:
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    port = server.server_address[1]
    url = f"http://127.0.0.1:{port}/page.html"
    try:
        close_extra_tabs(1)
        call("POST", "/navigate", {"url": url, "index": 0})
        wait(lambda: "lifecycle-fixture" in (tab_row(0).get("title") or ""), 30)
        ok("夹具页加载", "lifecycle-fixture" in (tab_row(0).get("title") or ""), tab_row(0))
        for _ in range(2):
            call("POST", "/new-tab", {"url": url})
        wait(lambda: len(call("GET", "/state").get("tabs") or []) >= 3, 10)
        ok("打开三个标签", len(call("GET", "/state").get("tabs") or []) >= 3)
        call("POST", "/switch-tab", {"index": 0})
        time.sleep(0.5)

        base = lifecycle()
        tabs = base.get("tabs") or []
        summary = base.get("summary") or {}
        state_tabs = call("GET", "/state").get("tabs") or []
        ok("初始生命周期报告可用",
           base.get("ok") is True and len(tabs) == len(state_tabs) >= 3
           and [r.get("index") for r in tabs] == list(range(len(tabs))),
           (base, len(state_tabs)))
        ok("初始计数守恒",
           summary.get("total") == len(tabs)
           and summary.get("total") == (summary.get("loaded", 0)
                                       + summary.get("waiting", 0)
                                       + summary.get("crashed", 0)),
           summary)
        ok("选中标签为 active/已加载，其余已加载或后台",
           tabs[0].get("selected") is True
           and tabs[0].get("stage") in ("active", "activeLoading")
           and all(r.get("stage") in ("active", "activeLoading", "backgroundLoaded",
                                      "backgroundLoading", "waitingActivation",
                                      "waitingNewTab", "crashed") for r in tabs),
           tabs)
        ids = [r.get("id") for r in tabs]
        ok("报告 id 与 /state 标签顺序一致",
           len(ids) == len(set(ids)) and all(r.get("id") for r in tabs)
           and len(ids) == len(state_tabs), ids)

        unexpected0, rebuilds0 = lazy_diag()
        for _ in range(3):
            call("GET", "/tabs/lifecycle")
        unexpected1, rebuilds1 = lazy_diag()
        ok("读取 /tabs/lifecycle 不创建意外 lazy webview",
           unexpected1 == unexpected0 and rebuilds1 == rebuilds0,
           (unexpected0, unexpected1, rebuilds0, rebuilds1))

        suspended = call("POST", "/tabs/suspend", {"action": "suspend", "index": 1})
        ok("桥可挂起非选中标签",
           suspended.get("ok") is True and suspended.get("suspended") is True, suspended)
        time.sleep(0.3)
        after_suspend = lifecycle()
        row1 = next((r for r in after_suspend.get("tabs") or [] if r.get("index") == 1), {})
        ok("挂起标签显示 waitingActivation",
           row1.get("stage") == "waitingActivation" and row1.get("suspended") is True
           and row1.get("hasSavedState") is True, row1)
        unexpected2, rebuilds2 = lazy_diag()
        ok("挂起后读取报告仍零意外懒建",
           unexpected2 == unexpected1 and rebuilds2 == rebuilds1,
           (unexpected1, unexpected2))

        call("POST", "/switch-tab", {"index": 1})
        loaded = wait(lambda: (tab_row(1).get("title") == "lifecycle-fixture"
                               and (tab_row(1).get("domNodes") or 0) > 0), 30)
        ok("激活挂起标签页面恢复", bool(loaded), tab_row(1))
        active_report = lifecycle()
        active_row = next((r for r in active_report.get("tabs") or [] if r.get("index") == 1), {})
        ok("激活后报告阶段为 active/activeLoading",
           active_row.get("selected") is True
           and active_row.get("stage") in ("active", "activeLoading")
           and active_row.get("hasLiveWebView") is True,
           active_row)

        # 空白新标签挂起 -> waitingNewTab
        call("POST", "/new-tab", {})
        blank_index = len(call("GET", "/state").get("tabs") or []) - 1
        call("POST", "/switch-tab", {"index": 0})
        time.sleep(0.3)
        call("POST", "/tabs/suspend", {"action": "suspend", "index": blank_index})
        time.sleep(0.3)
        blank_report = lifecycle()
        blank_row = next((r for r in blank_report.get("tabs") or []
                          if r.get("index") == blank_index), {})
        ok("空白新标签挂起显示 waitingNewTab",
           blank_row.get("stage") == "waitingNewTab" and blank_row.get("suspended") is True,
           blank_row)

        snap = call("GET", "/panel/snapshot?name=tablifecycle&width=620&height=430")
        ok("tablifecycle 离屏快照可拍",
           bool(snap.get("path")) and pathlib.Path(snap.get("path", "")).is_file()
           and (snap.get("total"), snap.get("waitingActivation"), snap.get("waitingNewTab"),
                snap.get("crashed")) == (4, 1, 1, 1),
           snap)

        # 干净退出同 dataDir 重启：恢复后非选中标签等待激活且不创建 webview
        if not relaunch(data_dir):
            print("✗ 受控重启后桥不可达")
            return 1
        restored = wait(lambda: (lifecycle() if bridge_up(timeout=1) else None), 30)
        ok("重启后 /tabs/lifecycle 可达", bool(restored and restored.get("ok") is True),
           restored)
        if restored:
            rtabs = restored.get("tabs") or []
            rsum = restored.get("summary") or {}
            sel = next((r for r in rtabs if r.get("selected")), None)
            waiting = [r for r in rtabs if r.get("stage") == "waitingActivation"]
            ok("重启后选中标签 active/加载中",
               bool(sel) and sel.get("stage") in ("active", "activeLoading"),
               sel)
            ok("重启后至少一个恢复标签 waitingActivation 且未建 webview",
               len(waiting) >= 1 and all(r.get("hasLiveWebView") is False
                                         and r.get("hasSavedState") is True for r in waiting),
               rtabs)
            ok("重启后计数守恒",
               rsum.get("total") == len(rtabs)
               and rsum.get("total") == (rsum.get("loaded", 0)
                                         + rsum.get("waiting", 0)
                                         + rsum.get("crashed", 0)),
               rsum)
            unexpected3, rebuilds3 = lazy_diag()
            call("GET", "/tabs/lifecycle")
            unexpected4, rebuilds4 = lazy_diag()
            ok("重启后读取报告零意外懒建",
               unexpected4 == unexpected3 and rebuilds4 == rebuilds3,
               (unexpected3, unexpected4, rebuilds3, rebuilds4))
    finally:
        server.shutdown()
        server.server_close()
    failed = [label for label, passed in checks if not passed]
    print(f"\n标签生命周期 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
