#!/usr/bin/env python3
"""离屏页面的档案继承 E2E（v0.9.3 件 3-1）：监视/数据集/工作流/任务跑到正确档案里。

夹具按档案种一个可区分 cookie：Work 档案登录后 `/whoami` 渲染
`COOKIE-OK desire_profile=work`，默认档案渲染 `NOCOOKIE`。流程：
切 Work → 新标签登录 → 建监视/数据集/工作流/任务（应从窗口捕获 Work）→
离屏跑监视与采集（拿到 Work cookie）→ 切回默认 → 同任务不带该 cookie（无跨档泄漏）。

前置：封闭实例在跑（run-targeted 起；不抢前台）。
用法：python3 tests/profile-offscreen-e2e.py
      （或 bash tests/run-targeted.sh profile-offscreen）
"""

import json
import pathlib
import sys
import threading
import time
import urllib.parse
import urllib.request
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
PORT = 8885
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=180):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def whoami_page() -> bytes:
    return b"""<!doctype html><html><body><div id="content"></div>
<script>
var c = document.cookie || "";
document.getElementById('content').textContent =
  c.indexOf('desire_profile=work') >= 0 ? 'COOKIE-OK ' + c : 'NOCOOKIE';
</script></body></html>"""


def rows_page() -> bytes:
    return b"""<!doctype html><html><body>
<div class="row"><span class="who">pending</span></div>
<script>
var c = document.cookie || "";
document.querySelector('.who').textContent =
  c.indexOf('desire_profile=work') >= 0 ? c : 'NOCOOKIE';
</script></body></html>"""


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if path == "/login":
            body = b"<html><body>login ok</body></html>"
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Set-Cookie", "desire_profile=work; Path=/")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        body = whoami_page() if path == "/whoami" else rows_page() if path == "/rows" else None
        if body is None:
            self.send_response(404)
            self.end_headers()
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def watch_preview(name):
    result = call("POST", "/watches/check", {"name": name}, timeout=60)
    return result.get("preview") or "", result


def read_collected_csv(result):
    path = pathlib.Path(result.get("path") or "")
    if not path.is_file():
        return ""
    return path.read_text(encoding="utf-8", errors="replace")


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()

    tag = uuid.uuid4().hex[:6]
    work_name = f"E2E-Work-{tag}"
    work_watch = f"e2e-work-watch-{tag}"
    default_watch = f"e2e-default-watch-{tag}"
    task_name = f"E2E-Task-{tag}"
    workflow_id = ""
    base_url = f"http://127.0.0.1:{PORT}"
    try:
        created = call("POST", "/profiles/add", {"name": work_name})
        ok("创建 Work 档案", created.get("ok") is True, created)
        work_id = created.get("id") or ""

        switched = call("POST", "/profiles/active", {"name": work_name})
        ok("切到 Work 档案", switched.get("ok") is True, switched)
        # 新标签使用该档案的 data store（已有标签保留旧会话，这是产品语义）。
        call("POST", "/new-tab", {"url": base_url + "/login"})
        time.sleep(1.5)

        added = call("POST", "/watches/add", {
            "name": work_watch, "url": base_url + "/whoami", "minutes": 5,
        })
        ok("Work 监视创建", added.get("ok") is True, added)
        work_preview, work_raw = watch_preview(work_watch)
        ok("Work 离屏抓取带登录态",
           "COOKIE-OK" in work_preview and "desire_profile=work" in work_preview,
           work_preview or work_raw)

        collected = call("POST", "/dataset/collect", {
            "url": base_url + "/rows", "rowSelector": ".row",
            "fieldsText": "who=.who", "maxPages": 1,
        })
        ok("Work 数据集采集成功", collected.get("ok") is True, collected)
        work_csv = read_collected_csv(collected)
        ok("Work 采集带登录态", "desire_profile=work" in work_csv and work_csv.strip() != "",
           work_csv[:200])

        template = call("POST", "/workflow/template", {
            "template": "load-more", "url": base_url + "/whoami",
        })
        workflow = template.get("workflow") or {}
        workflow_id = workflow.get("id") or ""
        ok("Work 工作流捕获档案",
           template.get("ok") is True and workflow.get("profileID") == work_id,
           workflow)

        task = call("POST", "/agent/tasks/create", {
            "name": task_name, "prompt": "e2e", "minutes": 120,
        })
        ok("Work 定时任务创建", task.get("ok") is True, task)
        tasks = call("GET", "/agent/tasks").get("tasks") or []
        row = next((t for t in tasks if t.get("name") == task_name), {})
        ok("任务行带档案名", row.get("profileName") == work_name and row.get("profileID") == work_id,
           row)

        watches = call("GET", "/watches").get("watches") or []
        work_row = next((w for w in watches if w.get("name") == work_watch), {})
        ok("监视行带档案名", work_row.get("profileName") == work_name, work_row)

        # 切回默认档案：同一夹具页面不应再看到 Work cookie。
        call("POST", "/profiles/active", {"name": ""})
        default_added = call("POST", "/watches/add", {
            "name": default_watch, "url": base_url + "/whoami", "minutes": 5,
        })
        ok("默认监视创建", default_added.get("ok") is True, default_added)
        default_preview, default_raw = watch_preview(default_watch)
        ok("默认档案不带 Work cookie",
           "NOCOOKIE" in default_preview and "desire_profile=work" not in default_preview,
           default_preview or default_raw)

        default_collected = call("POST", "/dataset/collect", {
            "url": base_url + "/rows", "rowSelector": ".row",
            "fieldsText": "who=.who", "maxPages": 1,
        })
        ok("默认数据集采集成功", default_collected.get("ok") is True, default_collected)
        default_csv = read_collected_csv(default_collected)
        ok("默认采集无跨档泄漏",
           "NOCOOKIE" in default_csv and "desire_profile=work" not in default_csv,
           default_csv[:200])
    finally:
        for name in (work_watch, default_watch):
            call("POST", "/watches/remove", {"name": name})
        if workflow_id:
            call("POST", "/workflow/delete", {"id": workflow_id})
        call("POST", "/agent/tasks/remove", {"name": task_name})
        call("POST", "/profiles/active", {"name": ""})
        call("POST", "/profiles/remove", {"name": work_name})
        server.shutdown()
        server.server_close()

    passed = sum(1 for _, value in checks if value)
    print(f"\n离屏档案继承 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
