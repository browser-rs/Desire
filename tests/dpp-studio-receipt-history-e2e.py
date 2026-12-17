#!/usr/bin/env python3
"""Studio 本地执行回执历史 E2E（v0.9.37 F-08）。

覆盖：成功本地执行写入回执历史（脱敏 URL、步骤无值）；阻断/失败尝试也记录 code；
未知 ticket 不写历史；clear 需 confirm；历史桥不泄露 fill/select 值；快照 PNG。
用法：python3 tests/dpp-studio-receipt-history-e2e.py（run-targeted dpp-studio-receipt-history）
前置：封闭实例。不占前台、不联网外站、不提交表单。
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
    def log_message(self, *args):
        pass

    def do_GET(self):
        payload = ('''<!doctype html><title>Receipt History Fixture</title>
<style>#hidden { display: none; }</style>
<form method="post" action="/submit">
  <input id="title" type="text">
  <select id="range"><option value="1d">1d</option><option value="7d">7d</option></select>
  <input id="hidden" type="text" style="display:none">
  <button id="refresh" type="button" onclick="window.__clicks=(window.__clicks||0)+1; this.setAttribute('data-clicked','1');">Refresh</button>
</form>''').encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def do_POST(self):
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b"ok")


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
    page_url = origin + "/compose?token=QUERYSECRET#frag"
    tab_index = None
    try:
        call("POST", "/new-tab", {"url": page_url})
        deadline = time.time() + 15
        loaded = False
        while time.time() < deadline:
            st = call("GET", "/state")
            if any(t.get("title") == "Receipt History Fixture" for t in st.get("tabs") or []):
                loaded = True
                break
            time.sleep(.15)
        ok("夹具页加载", loaded)
        if not loaded:
            return 1
        st = call("GET", "/state")
        tab_index = next((i for i, t in enumerate(st.get("tabs") or [])
                          if t.get("title") == "Receipt History Fixture"), None)
        if tab_index is None:
            return 1
        call("POST", "/switch-tab", {"index": tab_index})

        proto = {
            "protocolVersion": "desire/1", "profile": "ops",
            "actions": [
                {"name": "opsRefresh", "effects": "local",
                 "run": json.dumps([
                     {"fill": {"#title": "SECRET-VALUE-123"}},
                     {"select": {"#range": "7d"}},
                     {"click": "#refresh"},
                 ]),
                 "success": "#refresh[data-clicked='1']"},
                {"name": "opsHidden", "effects": "local",
                 "run": json.dumps([{"fill": {"#hidden": "HIDDEN-SECRET"}}])},
            ],
        }
        base = {"protocol": proto, "name": "receipt-history-fixture",
                "hosts": ["127.0.0.1"], "pathPrefixes": ["/compose"],
                "action": "opsRefresh"}

        before = call("GET", "/dpp/studio/executions").get("total", 0)
        prep = call("POST", "/dpp/studio/action-prepare", base)
        plan_hash = prep.get("planHash")
        approved = call("POST", "/dpp/studio/action-approve",
                        {**base, "planHash": plan_hash, "confirm": True})
        ticket_id = (approved.get("ticket") or {}).get("id")
        executed = call("POST", "/dpp/studio/action-execute", {"ticketID": ticket_id})
        ok("本地执行成功且响应带 receiptID/stored",
           executed.get("ok") is True and executed.get("stored") is True
           and bool(executed.get("receiptID")), executed)

        listing = call("GET", "/dpp/studio/executions?limit=20")
        after_success = listing.get("total", 0)
        newest = (listing.get("receipts") or [{}])[0]
        ok("历史新增一条 ok 回执：脱敏 URL、步骤/计数，不含值",
           after_success == before + 1 and newest.get("id") == executed.get("receiptID")
           and newest.get("actionName") == "opsRefresh" and newest.get("ok") is True
           and newest.get("postcondition") == "verified"
           and newest.get("pagePath") == origin + "/compose"
           and "QUERYSECRET" not in json.dumps(listing)
           and "SECRET-VALUE-123" not in json.dumps(listing)
           and "HIDDEN-SECRET" not in json.dumps(listing)
           and newest.get("stepCount") == 3 and newest.get("okSteps") == 3
           and all("value" not in step for step in newest.get("steps") or [])
           and newest.get("platformVerified") is False, newest)

        limited = call("GET", "/dpp/studio/executions?limit=1")
        ok("limit=1 只返回最新一条且 total 仍为总数",
           limited.get("count") == 1 and limited.get("total") == after_success
           and (limited.get("receipts") or [{}])[0].get("id") == newest.get("id"),
           limited)

        replay = call("POST", "/dpp/studio/action-execute", {"ticketID": ticket_id})
        after_replay = call("GET", "/dpp/studio/executions").get("total", 0)
        ok("重复票据执行被拒 ticket-consumed 并记录一条失败回执",
           replay.get("ok") is False and replay.get("code") == "ticket-consumed"
           and replay.get("stored") is True
           and after_replay == after_success + 1,
           replay)
        newest_replay = (call("GET", "/dpp/studio/executions?limit=5").get("receipts") or [{}])[0]
        ok("ticket-consumed 回执为 ok=false/postcondition=not-run 且无值",
           newest_replay.get("ok") is False
           and newest_replay.get("code") == "ticket-consumed"
           and newest_replay.get("postcondition") == "not-run"
           and "SECRET-VALUE-123" not in json.dumps(newest_replay), newest_replay)

        # 目标 disabled → 阻断，但已知票据的尝试应写入 blocked 历史。
        prep2 = call("POST", "/dpp/studio/action-prepare", base)
        approved2 = call("POST", "/dpp/studio/action-approve", {
            **base, "planHash": prep2.get("planHash"), "confirm": True})
        ticket2 = (approved2.get("ticket") or {}).get("id")
        call("POST", "/execute", {"index": tab_index,
                                  "js": "document.querySelector('#refresh').disabled = true;"})
        blocked = call("POST", "/dpp/studio/action-execute", {"ticketID": ticket2})
        ok("目标 disabled 执行阻断并记录 blocked 回执",
           blocked.get("ok") is False and blocked.get("code") == "target-disabled"
           and call("GET", "/dpp/studio/executions").get("total", 0) == after_replay + 1,
           blocked)
        newest2 = (call("GET", "/dpp/studio/executions?limit=5").get("receipts") or [{}])[0]
        ok("blocked 历史包含 code/postcondition=not-run 且无值",
           newest2.get("ok") is False and newest2.get("code") == "target-disabled"
           and newest2.get("postcondition") == "not-run"
           and "SECRET-VALUE-123" not in json.dumps(newest2), newest2)

        unknown = call("POST", "/dpp/studio/action-execute", {
            "ticketID": "00000000-0000-4000-8000-000000000000"})
        ok("未知 ticket 不写历史",
           unknown.get("ok") is False and unknown.get("code") == "ticket-missing"
           and unknown.get("stored") is False
           and call("GET", "/dpp/studio/executions").get("total", 0) == after_replay + 1,
           unknown)

        no_confirm = call("POST", "/dpp/studio/executions/clear", {})
        ok("清空历史缺 confirm → confirm-required",
           no_confirm.get("ok") is False and no_confirm.get("code") == "confirm-required",
           no_confirm)
        cleared = call("POST", "/dpp/studio/executions/clear", {"confirm": True})
        after_clear = call("GET", "/dpp/studio/executions")
        ok("确认清空后历史为空且文件不含旧记录",
           cleared.get("ok") is True and cleared.get("cleared") is True
           and after_clear.get("total") == 0 and after_clear.get("receipts") == [],
           cleared)

        snap = call("GET", "/panel/snapshot?name=dppstudioreceipts")
        ok("dppstudioreceipts 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", ""))
           and os.path.getsize(snap.get("path", "")) > 1000, snap)
    finally:
        try:
            call("POST", "/dpp/studio/executions/clear", {"confirm": True})
        except Exception:
            pass
        try:
            if tab_index is not None:
                st = call("GET", "/state")
                for i in range(len(st.get("tabs") or []) - 1, -1, -1):
                    if (st["tabs"][i].get("url") or "").startswith(origin):
                        call("POST", "/close-tab", {"index": i})
        except Exception:
            pass
        server.shutdown()
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
