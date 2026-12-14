#!/usr/bin/env python3
r"""阅读列表批量离线缓存 E2E（v0.9.23 ①-1）。

本地 HTTP 夹具：3 篇公开页 → `POST /reading-list/cache-all`（并发 2）→ 轮询
`cache-status` 到 running=false → 每条 cachedFile 存在且非空；再次调用全部跳过
（queued 0）；删除中的条目（排在两个慢页之后）被跳过且不留孤儿文件；开启自动
缓存开关后新增条目自动缓存；清理夹具条目并关回开关。

前置：封闭实例（run-targeted 起）。
用法：python3 tests/reading-list-cache-e2e.py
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

PAGE = """<!doctype html><html><head><meta charset="utf-8"><title>{title}</title></head>
<body><h1>{title}</h1><p>{body}</p></body></html>"""


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/slow":
            time.sleep(4)
        title = "AA" if path == "/a" else (
            "BB" if path == "/b" else ("CC" if path == "/c" else f"Page {path}"))
        body = ("fixture body " * 40) + path
        payload = PAGE.format(title=title, body=body).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def items_by_url():
    return {i.get("url"): i for i in call("GET", "/reading-list").get("items") or []}


def status():
    return call("GET", "/reading-list/cache-status")


def wait_status(predicate, timeout=90):
    deadline = time.time() + timeout
    last = {}
    while time.time() < deadline:
        last = status()
        try:
            if predicate(last):
                return last
        except Exception:
            pass
        time.sleep(0.5)
    return last


def cache_dir():
    data = instance_data_dir()
    return pathlib.Path(data) / "ReadingListCache" if data else None


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    base = f"http://127.0.0.1:{server.server_address[1]}"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    urls = {key: f"{base}/{key}" for key in ("a", "b", "c", "slow1", "slow2", "victim", "auto")}
    try:
        call("POST", "/settings/reading-list-auto-cache", {"enabled": False})
        for key in ("a", "b", "c"):
            call("POST", "/reading-list/add", {"title": f"RL {key}", "url": urls[key]})
        rows = items_by_url()
        ok("三条夹具入列且尚未缓存",
           all(urls[k] in rows and rows[urls[k]].get("cached") is False for k in ("a", "b", "c")),
           list(rows))

        started = call("POST", "/reading-list/cache-all")
        ok("cache-all 入队 3 条", started.get("ok") is True and started.get("queued") == 3,
           started)
        final = wait_status(lambda s: not s.get("running")
                            and s.get("progress", {}).get("pending") == 0, timeout=90)
        progress = final.get("progress") or {}
        ok("进度收敛：done=3 failed=0",
           final.get("running") is False and progress.get("total") == 3
           and progress.get("done") == 3 and progress.get("failed") == 0,
           final)
        rows = items_by_url()
        cached_ok = True
        detail = []
        for key in ("a", "b", "c"):
            row = rows.get(urls[key]) or {}
            path = pathlib.Path(row.get("cachedPath") or "")
            good = row.get("cached") is True and path.is_file() and path.stat().st_size > 0
            cached_ok = cached_ok and good
            detail.append((key, row.get("cached"), path.stat().st_size if path.is_file() else 0))
        ok("三条都有非空 .webarchive 离线文件", cached_ok, detail)

        again = call("POST", "/reading-list/cache-all")
        ok("再次调用全部跳过（queued 0）",
           again.get("ok") is True and again.get("queued") == 0, again)

        removed_c = rows[urls["c"]].get("cachedPath")
        call("POST", "/reading-list/remove", {"url": urls["c"]})
        ok("删除条目同时删离线文件",
           removed_c and not pathlib.Path(removed_c).exists())

        # 删除中的队列条目：慢页占 2 个并发槽，victim 排队等待时被删 → 跳过。
        for key in ("victim", "slow1", "slow2"):
            call("POST", "/reading-list/add", {"title": f"RL {key}", "url": urls[key]})
        victim_row = items_by_url()[urls["victim"]]
        started = call("POST", "/reading-list/cache-all")
        call("POST", "/reading-list/remove", {"url": urls["victim"]})
        final = wait_status(lambda s: not s.get("running")
                            and s.get("progress", {}).get("pending") == 0, timeout=90)
        progress = final.get("progress") or {}
        ok("排队中被删的条目被跳过（不计失败）",
           started.get("queued") == 3 and progress.get("total") == 3
           and progress.get("done") == 3 and progress.get("failed") == 0,
           (started, final))
        folder = cache_dir()
        victim_file = folder / f"{victim_row.get('id')}.webarchive" if folder else None
        ok("被删条目的缓存文件不残留",
           victim_file is not None and not victim_file.exists(),
           str(victim_file))

        enabled = call("POST", "/settings/reading-list-auto-cache", {"enabled": True})
        ok("开启自动缓存开关", enabled.get("ok") is True
           and enabled.get("autoCacheOnAdd") is True, enabled)
        call("POST", "/reading-list/add", {"title": "RL auto", "url": urls["auto"]})
        deadline = time.time() + 40
        auto_cached = False
        while time.time() < deadline:
            row = items_by_url().get(urls["auto"]) or {}
            if row.get("cached") is True and (
                    pathlib.Path(row.get("cachedPath") or "").is_file()):
                auto_cached = True
                break
            time.sleep(0.5)
        ok("开启后新增条目自动缓存", auto_cached, items_by_url().get(urls["auto"]))
        call("POST", "/settings/reading-list-auto-cache", {"enabled": False})
        ok("关回自动缓存开关",
           status().get("autoCacheOnAdd") is False)
    finally:
        try:
            call("POST", "/settings/reading-list-auto-cache", {"enabled": False})
        except Exception:
            pass
        for url in urls.values():
            try:
                call("POST", "/reading-list/remove", {"url": url})
            except Exception:
                pass
        server.shutdown()

    failed = [label for label, good in checks if not good]
    print(f"\n阅读列表批量缓存 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
