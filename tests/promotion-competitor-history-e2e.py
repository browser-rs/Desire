#!/usr/bin/env python3
"""竞品变化历史 E2E（v0.9.37 P-08）。

覆盖：首次检查 baseline → 不变 check unchanged → 文案变化 changed（计数/摘录/摘要）；
GET 历史按最新在前、只含受限摘录、不返回整页原文；非法/不存在源错误码；
删除来源清历史；快照 PNG。
用法：python3 tests/promotion-competitor-history-e2e.py（run-targeted promotion-competitor-history）
前置：封闭实例。不占前台、不联网外站（仅本地假页）。
"""
import http.server
import json
import os
import pathlib
import sys
import threading
import time
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"), flush=True)


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


class Fixture(http.server.BaseHTTPRequestHandler):
    body = "Competitor v1\nPrice 19\nPlan A\n"

    def log_message(self, *args):
        pass

    def do_GET(self):
        payload = f"<html><body><pre>{type(self).body}</pre></body></html>".encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = f"http://127.0.0.1:{server.server_port}"
    tag = f"p08-{int(time.time())}"
    source_id = None
    try:
        added = call("POST", "/promotion/competitor/source", {
            "action": "add", "name": f"Fixture {tag}", "url": origin + "/pricing"})
        source_id = added.get("id")
        ok("创建本地假竞品来源", bool(source_id) and added.get("ok") is True, added)
        if not source_id:
            return 1
        initial_history = call("GET", f"/promotion/competitor/history?sourceID={source_id}")
        ok("新来源历史为空",
           initial_history.get("ok") is True and initial_history.get("count") == 0, initial_history)

        first = call("POST", "/promotion/competitor/check", {"id": source_id})
        ok("首次检查生成 baseline（changed 摘要但不伪造增删摘录）",
           first.get("ok") is True and first.get("changed") is True
           and first.get("historyCount") == 1
           and any(token in (first.get("summary") or "")
                   for token in ("First snapshot", "首次快照")), first)
        listing = call("GET", f"/promotion/competitor/history?sourceID={source_id}")
        entries = listing.get("entries") or []
        ok("baseline 记录字段：kind/url/hash/usedView/0 增删",
           len(entries) == 1 and entries[0].get("kind") == "baseline"
           and entries[0].get("url") == origin + "/pricing"
           and len(entries[0].get("contentHash") or "") == 64
           and entries[0].get("addedCount") == 0
           and entries[0].get("removedCount") == 0
           and entries[0].get("usedView") is False, listing)
        ok("baseline 摘要非空且不含整页快照标记",
           bool(entries[0].get("summary"))
           and "<html" not in json.dumps(entries[0]).lower()
           and entries[0].get("added") == [] and entries[0].get("removed") == [],
           entries[0])

        second = call("POST", "/promotion/competitor/check", {"id": source_id})
        ok("内容不变检查 → unchanged、摘要为空",
           second.get("ok") is True and second.get("changed") is False
           and second.get("historyCount") == 2, second)
        listing = call("GET", f"/promotion/competitor/history?sourceID={source_id}")
        entries = listing.get("entries") or []
        ok("历史最新在前：unchanged 在 baseline 前",
           len(entries) == 2 and entries[0].get("kind") == "unchanged"
           and entries[0].get("summary") == "" and entries[1].get("kind") == "baseline",
           entries)

        Fixture.body = "Competitor v2\nPrice 21\nNew feature launched\n"
        third = call("POST", "/promotion/competitor/check", {"id": source_id})
        ok("内容变化检查 → changed，返回摘要与历史计数",
           third.get("ok") is True and third.get("changed") is True
           and third.get("historyCount") == 3
           and "+" in (third.get("summary") or ""), third)
        listing = call("GET", f"/promotion/competitor/history?sourceID={source_id}")
        latest = (listing.get("entries") or [{}])[0]
        ok("changed 记录：计数/摘录/truncated 字段且不含整页快照",
           listing.get("count") == 3 and listing.get("name") == f"Fixture {tag}"
           and latest.get("kind") == "changed"
           and latest.get("addedCount", 0) >= 2 and latest.get("removedCount", 0) >= 1
           and "Competitor v2" in (latest.get("added") or [])
           and "Price 21" in (latest.get("added") or [])
           and "Plan A" in (latest.get("removed") or [])
           and "totalLines" in latest and latest.get("truncated") is False
           and all(len(line) <= 160 for line in (latest.get("added") or []))
           and "<html" not in json.dumps(latest).lower()
           and "<pre" not in json.dumps(latest).lower(), latest)

        bad = call("GET", "/promotion/competitor/history?sourceID=not-a-uuid")
        missing = call("POST", "/promotion/competitor/check", {
            "id": "00000000-0000-4000-8000-000000000000"})
        ok("非法/不存在来源返回稳定错误码",
           bad.get("code") == "invalid-input" and missing.get("code") == "source-not-found",
           (bad, missing))

        snap = call("GET", "/panel/snapshot?name=competitorhistory")
        ok("competitorhistory 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", ""))
           and os.path.getsize(snap.get("path", "")) > 1000, snap)

        removed = call("POST", "/promotion/competitor/source", {
            "action": "remove", "id": source_id})
        source_id = None
        after_remove = call("GET", f"/promotion/competitor/history?sourceID={listing.get('sourceID')}")
        ok("删除来源同时清除本机历史",
           removed.get("ok") is True and after_remove.get("code") == "source-not-found",
           (removed, after_remove))
    finally:
        if source_id:
            call("POST", "/promotion/competitor/source", {"action": "remove", "id": source_id})
        server.shutdown()
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
