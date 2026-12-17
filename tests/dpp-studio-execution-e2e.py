#!/usr/bin/env python3
"""DPP Studio 受控本地执行 E2E（v0.9.36 F-07）。

覆盖：prepare 只读计划/目标校验/值隐藏；approve 需 confirm+planHash 生成一次性票据；
execute 白名单 fill/select/click 本地成功、postcondition 验证、票据单次消费；
重复执行 ticket-consumed；目标变化阻断且不重放；出站/风险点击拒绝；快照。
用法：python3 tests/dpp-studio-execution-e2e.py（run-targeted dpp-studio-execution）
前置：封闭实例。不占前台、不联网、不提交表单。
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
import urllib.parse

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
    posts = 0

    def log_message(self, *args):
        pass

    def do_POST(self):
        type(self).posts += 1
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b"ok")

    def do_GET(self):
        parsed = urllib.parse.urlsplit(self.path)
        if parsed.path == "/compose":
            payload = ('''<!doctype html><title>Studio Execute Fixture</title>
<style>#hidden { display: none; }</style>
<form method="post" action="/submit">
  <input id="title" type="text">
  <select id="range"><option value="1d">1d</option><option value="7d">7d</option><option value="30d">30d</option></select>
  <input id="hidden" type="text" style="display:none">
  <button id="refresh" type="button" onclick="window.__clicks=(window.__clicks||0)+1; this.setAttribute('data-clicked','1');">Refresh</button>
  <button id="submit" type="submit" onclick="window.__submits=(window.__submits||0)+1; return false;">Submit</button>
</form>''').encode()
        else:
            payload = b'<!doctype html><title>Other Fixture</title>'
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
    page_url = origin + "/compose"
    try:
        call("POST", "/new-tab", {"url": page_url})
        deadline = time.time() + 15
        loaded = False
        while time.time() < deadline:
            st = call("GET", "/state")
            if any(t.get("title") == "Studio Execute Fixture" and t.get("loading") is False
                   for t in st.get("tabs") or []):
                loaded = True
                break
            time.sleep(.15)
        ok("夹具页加载", loaded)
        if not loaded:
            return 1
        st = call("GET", "/state")
        idx = next((i for i, t in enumerate(st.get("tabs") or [])
                    if t.get("title") == "Studio Execute Fixture"), None)
        if idx is None:
            return 1
        call("POST", "/switch-tab", {"index": idx})

        def execute(js):
            return call("POST", "/execute", {"index": idx, "js": js}).get("result")

        run_ok = json.dumps([
            {"fill": {"#title": "HelloSecret"}},
            {"select": {"#range": "7d"}},
            {"click": "#refresh"},
        ])
        run_outbound = json.dumps([{"fill": {"#title": "OutboundSecret"}}, {"click": "#refresh"}])
        run_risky = json.dumps([{"click": "#submit"}])
        run_hidden = json.dumps([{"fill": {"#hidden": "HiddenSecret"}}])
        run_nav = json.dumps([{"navigate": "https://example.com/"}])
        proto = {
            "protocolVersion": "desire/1", "profile": "ops",
            "actions": [
                {"name": "opsRefresh", "effects": "local", "run": run_ok,
                 "success": "#refresh[data-clicked='1']"},
                {"name": "opsPublish", "effects": "outbound", "run": run_outbound},
                {"name": "opsSubmit", "effects": "local", "run": run_risky},
                {"name": "opsHidden", "effects": "local", "run": run_hidden},
                {"name": "opsNavigate", "effects": "local", "run": run_nav},
            ],
        }
        base = {"protocol": proto, "name": "studio-execute-fixture",
                "hosts": ["127.0.0.1"], "pathPrefixes": ["/compose"],
                "action": "opsRefresh"}

        prep = call("POST", "/dpp/studio/action-prepare", base)
        hash1 = prep.get("planHash")
        ok("prepare 只读计划：ok、local、3 steps、值隐藏、无页面写入",
           prep.get("ok") is True and prep.get("effectsClass") == "local"
           and prep.get("blockers") == [] and len(prep.get("steps") or []) == 3
           and len(str(hash1 or "")) == 16
           and all("value" not in s for s in prep.get("steps") or [])
           and (prep.get("steps") or [{}])[0].get("valueHidden") is True
           and (prep.get("steps") or [{}, {}])[1].get("valueHidden") is True
           and (prep.get("steps") or [{}, {}, {}])[2].get("valueHidden") is False
           and "HelloSecret" not in json.dumps(prep)
           and execute("document.querySelector('#title').value") == ""
           and execute("window.__clicks || 0") == 0
           and execute("localStorage.length") == 0, prep)

        bad_confirm = call("POST", "/dpp/studio/action-approve", {**base, "planHash": hash1})
        ok("approve 缺 confirm 拒绝",
           bad_confirm.get("ok") is False and bad_confirm.get("code") == "confirm-required",
           bad_confirm)
        stale = call("POST", "/dpp/studio/action-approve",
                     {**base, "planHash": "0000000000000000", "confirm": True})
        ok("approve planHash 不匹配 → plan-stale",
           stale.get("ok") is False and stale.get("code") == "plan-stale", stale)

        approved = call("POST", "/dpp/studio/action-approve",
                        {**base, "planHash": hash1, "confirm": True})
        ticket = approved.get("ticket") or {}
        tid = ticket.get("id")
        ok("approve 生成一次性票据且不泄露值",
           approved.get("ok") is True and bool(tid) and ticket.get("oneTime") is True
           and ticket.get("planHash") == hash1 and ticket.get("consumed") is False
           and (ticket.get("expiresAt") or 0) > (ticket.get("issuedAt") or 0)
           and "HelloSecret" not in json.dumps(approved), approved)

        missing_ticket = call("POST", "/dpp/studio/action-execute", {
            "ticketID": "00000000-0000-4000-8000-000000000000"})
        ok("未知票据拒绝/ticket-missing",
           missing_ticket.get("ok") is False and missing_ticket.get("code") == "ticket-missing",
           missing_ticket)

        ran = call("POST", "/dpp/studio/action-execute", {"ticketID": tid})
        ok("execute 成功：3 步 ok、postcondition verified、页面值/点击生效",
           ran.get("ok") is True and ran.get("postcondition") == "verified"
           and len(ran.get("steps") or []) == 3
           and all(s.get("status") == "ok" for s in ran.get("steps") or [])
           and "HelloSecret" not in json.dumps(ran)
           and execute("document.querySelector('#title').value") == "HelloSecret"
           and execute("document.querySelector('#range').value") == "7d"
           and execute("window.__clicks || 0") == 1
           and execute("window.__submits || 0") == 0
           and execute("localStorage.length") == 0
           and (execute("location.href") or "").startswith(page_url), ran)

        replay = call("POST", "/dpp/studio/action-execute", {"ticketID": tid})
        ok("同一票据重放被拒绝 ticket-consumed",
           replay.get("ok") is False and replay.get("code") == "ticket-consumed"
           and execute("window.__clicks || 0") == 1, replay)

        for action, expected in [("opsPublish", "effect-requires-approval"),
                                 ("opsSubmit", "step-risk-floor"),
                                 ("opsHidden", "target-hidden"),
                                 ("opsNavigate", "step-risk-floor")]:
            p = call("POST", "/dpp/studio/action-prepare", {**base, "action": action})
            ok(f"{action} prepare 阻断 {expected}",
               expected in (p.get("blockers") or []), p)
        out_prep = call("POST", "/dpp/studio/action-prepare", {**base, "action": "opsPublish"})
        out_approve = call("POST", "/dpp/studio/action-approve", {
            **base, "action": "opsPublish", "planHash": out_prep.get("planHash"),
            "confirm": True})
        ok("出站动作即使带 hash+confirm 也不能批准",
           out_approve.get("ok") is False and out_approve.get("code") == "effect-requires-approval",
           out_approve)

        # 票据创建后目标变化：execute 阻断并消费票据，不可重试。
        prep2 = call("POST", "/dpp/studio/action-prepare", base)
        appr2 = call("POST", "/dpp/studio/action-approve", {
            **base, "planHash": prep2.get("planHash"), "confirm": True})
        tid2 = (appr2.get("ticket") or {}).get("id")
        execute("document.querySelector('#range').remove()")
        blocked = call("POST", "/dpp/studio/action-execute", {"ticketID": tid2})
        again = call("POST", "/dpp/studio/action-execute", {"ticketID": tid2})
        ok("目标变化后 execute 阻断 target-missing 且票据已消费不可重放",
           blocked.get("ok") is False and blocked.get("code") == "target-missing"
           and again.get("ok") is False and again.get("code") == "ticket-consumed"
           and execute("window.__clicks || 0") == 1,
           (blocked, again))

        snap = call("GET", "/panel/snapshot?name=dppstudioexecution")
        ok("dppstudioexecution 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", ""))
           and os.path.getsize(snap.get("path", "")) > 1000, snap)
    finally:
        try:
            st = call("GET", "/state")
            for i in range(len(st.get("tabs") or []) - 1, -1, -1):
                t = (st.get("tabs") or [])[i]
                if origin in (t.get("url") or ""):
                    call("POST", "/close-tab", {"index": i})
        except Exception:
            pass
        server.shutdown()
        server.server_close()
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
