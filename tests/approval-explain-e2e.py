#!/usr/bin/env python3
"""审批决定解释 E2E（v0.9.31 A-01）。

走真实 AgentSessionStore.gate：桥设全局/站点策略与 site-agent-prefs，/approvals/simulate
触发真实审批，断言 /approvals/history 与 /agent/approvals 的 explanation 与实际分支一致、
旧默认/确认原因可解释、敏感参数不进入解释、策略本身不被改变；离屏快照 approvalreasons。
前置：封闭实例。用法：python3 tests/approval-explain-e2e.py
"""
import json
import pathlib
import sys
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
TOOL = "e2eExplainTool"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {str(detail)[:300]}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def wait_until(fn, timeout=5.0):
    end = time.time() + timeout
    last = None
    while time.time() < end:
        last = fn()
        if last:
            return last
        time.sleep(0.1)
    return last


def history_for(tool, count=20):
    rows = call("GET", f"/approvals/history?count={count}").get("history") or []
    return next((r for r in rows if r.get("tool") == tool), None)


def set_global(mode):
    return call("POST", "/approvals/policy/mode", {"tool": TOOL, "mode": mode})


def simulate(risk="dangerous", args='{"secret":"TOPSECRET-EXPLAIN-42"}'):
    return call("POST", "/approvals/simulate",
                {"tool": TOOL, "arguments": args, "risk": risk})


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    if (state.get("startup") or {}).get("prefs") != "isolated":
        print("✗ 需要封闭实例")
        return 2
    host = "127.0.0.1"
    site_pref_set = False
    try:
        # 1) 全局 allow：simulate 走真实 gate，应允许并记录 global-policy-allow。
        set_global("allow")
        simulate()
        row = wait_until(lambda: (lambda r: r if r and r.get("explanation") else None)(history_for(TOOL)))
        exp = (row or {}).get("explanation") or {}
        ok("全局允许：历史解释 outcome=allowed + global-policy-allow",
           exp.get("outcome") == "allowed"
           and "global-policy-allow" in (exp.get("reasonCodes") or [])
           and exp.get("effectiveMode") == "allow"
           and exp.get("policyDecision") == "allow" and exp.get("policyScope") == "global",
           (row, exp))
        ok("解释不包含敏感参数/网页内容/正文值",
           "TOPSECRET" not in json.dumps(row, ensure_ascii=False)
           and "arguments" not in json.dumps(exp, ensure_ascii=False), row)

        # 2) 全局 deny：simulate 应拒绝，history 记 global-policy-deny。
        before_count = len(call("GET", "/approvals/history?count=50").get("history") or [])
        set_global("deny")
        simulate()
        row = wait_until(lambda: (lambda r: r if r and len(call("GET", "/approvals/history?count=50").get("history") or []) > before_count else None)(history_for(TOOL)))
        exp = (row or {}).get("explanation") or {}
        ok("全局拒绝：历史解释 outcome=denied + global-policy-deny",
           exp.get("outcome") == "denied"
           and "global-policy-deny" in (exp.get("reasonCodes") or [])
           and exp.get("policyDecision") == "deny",
           (row, exp))

        # 3) 默认 ask + 危险级：模拟待批，检查 /agent/approvals explanation，再拒绝并核对 history 保存了快照。
        set_global("ask")
        simulate()
        pending = wait_until(lambda: (lambda b: b if b.get("pending") else None)(call("GET", "/agent/approvals")))
        pexp = (pending or {}).get("explanation") or {}
        ok("待批审批：默认询问+危险级原因码与策略上下文",
           pending is not None and pexp.get("outcome") == "needs-confirmation"
           and "dangerous-risk" in (pexp.get("reasonCodes") or [])
           and "default-ask" in (pexp.get("reasonCodes") or [])
           and pexp.get("effectiveMode") == "ask",
           (pending, pexp))
        ok("待批卡 explanation 不含参数值",
           "TOPSECRET" not in json.dumps(pexp, ensure_ascii=False), pexp)
        resolved = call("POST", "/agent/approvals/resolve", {"decision": "deny"})
        row = wait_until(lambda: (lambda r: r if r and r.get("source") == "ui" else None)(history_for(TOOL)))
        rexp = (row or {}).get("explanation") or {}
        ok("拒绝待批：ui 历史保留待批时的 explanation 快照且结果是 denied 历史行",
           resolved.get("ok") is True and row is not None
           and "dangerous-risk" in (rexp.get("reasonCodes") or []) and rexp.get("outcome") == "needs-confirmation",
           (resolved, row))

        # 4) 站点 allow + forceConfirm：站点规则允许但仍强制确认（本站点 127.0.0.1）。
        # 先打开一个本机页面让当前 tab host = 127.0.0.1（不联网）。
        import http.server
        import threading
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), http.server.BaseHTTPRequestHandler)
        port = server.server_address[1]
        class Quiet(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                self.send_response(200); self.send_header("Content-Type", "text/html")
                self.end_headers(); self.wfile.write(b"<html><body>ok</body></html>")
            def log_message(self, *args): pass
        server.RequestHandlerClass = Quiet
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            call("POST", "/navigate", {"url": f"http://127.0.0.1:{port}/"})
            time.sleep(0.6)
            call("POST", "/approvals/policy/site-mode", {"tool": TOOL, "host": host, "mode": "allow"})
            call("POST", "/site-agent-prefs", {"host": host, "requireConfirmation": True})
            site_pref_set = True
            simulate()
            pending = wait_until(lambda: (lambda b: b if b.get("pending") else None)(call("GET", "/agent/approvals")))
            sexp = (pending or {}).get("explanation") or {}
            ok("站点 allow + 强制确认：同时列站点规则允许与强制确认/危险原因",
               pending is not None
               and "site-policy-allow" in (sexp.get("reasonCodes") or [])
               and "force-confirm" in (sexp.get("reasonCodes") or [])
               and "dangerous-risk" in (sexp.get("reasonCodes") or [])
               and sexp.get("policyScope") == "site" and sexp.get("policyDecision") == "allow",
               (pending, sexp))
            resolved = call("POST", "/agent/approvals/resolve", {"decision": "deny"})
            ok("站点待批拒绝成功且不留 pending", resolved.get("ok") is True)
            # 5) 全局 allow 被站点 deny 压过：实际 deny 原因必须是 site-policy-deny。
            set_global("allow")
            call("POST", "/approvals/policy/site-mode", {"tool": TOOL, "host": host, "mode": "deny"})
            call("POST", "/site-agent-prefs", {"host": host, "requireConfirmation": False})
            before_count = len(call("GET", "/approvals/history?count=80").get("history") or [])
            simulate()
            row = wait_until(lambda: (lambda r: r if r and len(call("GET", "/approvals/history?count=80").get("history") or []) > before_count else None)(history_for(TOOL)))
            dexp = (row or {}).get("explanation") or {}
            ok("站点 deny 压过全局 allow：记录 site-policy-deny 且 scope=site",
               dexp.get("outcome") == "denied"
               and "site-policy-deny" in (dexp.get("reasonCodes") or [])
               and dexp.get("policyScope") == "site"
               and dexp.get("effectiveMode") == "allow",
               (row, dexp))
            ok("站点拒绝后 /agent/approvals 无待批", call("GET", "/agent/approvals").get("pending") is False)
        finally:
            server.shutdown()
            server.server_close()
            call("POST", "/site-agent-prefs/remove", {"host": host})
            call("POST", "/approvals/policy/site-mode", {"tool": TOOL, "host": host, "mode": "ask"})

        # 6) 离屏快照：原因列表可从 Core 实测渲染。
        snap = call("GET", "/panel/snapshot?name=approvalreasons&width=420&height=220")
        p = pathlib.Path(snap.get("path") or "")
        ok("approvalreasons 离屏快照可拍且原因码完整",
           p.is_file() and p.stat().st_size > 500 and snap.get("width", 0) > 0
           and set(snap.get("reasonCodes") or []) == {"site-policy-allow", "force-confirm", "dangerous-risk"},
           snap)

        # 7) 策略清理还原：恢复全局 ask 并确认工具不被本次测试留下规则。
        set_global("ask")
        policies = call("GET", "/approvals/policy").get("rules") or []
        left = [r for r in policies if r.get("tool") == TOOL]
        ok("测试收尾：策略已恢复不残留 e2eExplainTool 规则", not left, left)
        ok("未出现旧历史缺省伪造：本次实测记录均带真实 explanation",
           all(r.get("explanation") for r in (call("GET", "/approvals/history?count=80").get("history") or [])
               if r.get("tool") == TOOL))
    finally:
        try:
            call("POST", "/site-agent-prefs/remove", {"host": host})
            call("POST", "/approvals/policy/mode", {"tool": TOOL, "mode": "ask"})
            call("POST", "/approvals/policy/site-mode", {"tool": TOOL, "host": host, "mode": "ask"})
        except Exception:
            pass
    failed = [label for label, passed in checks if not passed]
    print(f"\n审批决定解释 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
