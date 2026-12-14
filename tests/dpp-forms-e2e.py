#!/usr/bin/env python3
"""DPP forms 实时值 + Studio 采集 E2E（v0.9.6 件 ⑩）：安装一个 forms 适配器后，
pageExtract 必须读到输入框的**实时值**、勾选状态与下拉当前值，同时 `@value`
仍按属性读取（显式 attr 不被实时值顶掉）。

前置：封闭实例（run-targeted 会带 --fresh 启动）。本脚本自起 127.0.0.1:8878。
用法：python3 tests/dpp-forms-e2e.py
（或 bash tests/run-targeted.sh dpp-forms）
"""

import json
import pathlib
import sys
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
PORT = 8878
checks = []

PAGE = """<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>DPP forms fixture</title></head>
<body>
<form id="form">
  <label>Email <input id="email" name="email" type="email" value="seed@example.com"></label>
  <label>Plan
    <select id="plan" name="plan">
      <option value="basic">Basic</option>
      <option value="pro">Pro</option>
    </select>
  </label>
  <label><input id="terms" name="terms" type="checkbox"> I agree</label>
  <label>Password <input id="password" name="password" type="password"></label>
</form>
<script>
  document.getElementById('email').value = 'live@example.com';
  document.getElementById('plan').value = 'pro';
  document.getElementById('terms').checked = true;
</script>
</body></html>
"""


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=60) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def wait_ready(selector="#email", timeout=15.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            if call("POST", "/execute", {
                "js": "document.readyState === 'complete' && !!document.querySelector(%s)"
                      % json.dumps(selector)}).get("result") is True:
                return True
        except Exception:
            pass
        time.sleep(0.2)
    return False


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith("/form"):
            body = PAGE.encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)
            return
        self.send_response(404)
        self.end_headers()

    def log_message(self, *args):
        pass


def check_action_approvals():
    """v0.9.23 ⑩：逐动作 deny 持久化且压过 allow。"""
    host, action = "dpp-deny.test", "submit"
    try:
        call("POST", "/dpp/action-approvals/revoke", {"host": host, "action": action})
        call("POST", "/dpp/action-approvals/allow", {"host": host, "action": action})
        rules = call("GET", "/dpp/action-approvals").get("rules") or []
        entry = next((r for r in rules if r.get("host") == host and r.get("action") == action), {})
        ok("逐动作审批：allow 记录（decision=allow）",
           entry.get("decision") == "allow", str(entry))
        denied = call("POST", "/dpp/action-approvals/deny", {"host": host, "action": action})
        rules = call("GET", "/dpp/action-approvals").get("rules") or []
        entry = next((r for r in rules if r.get("host") == host and r.get("action") == action), {})
        ok("逐动作审批：deny 替换 allow（decision=deny）",
           denied.get("ok") is True and entry.get("decision") == "deny", str(entry))
        call("POST", "/dpp/action-approvals/allow", {"host": host, "action": action})
        rules = call("GET", "/dpp/action-approvals").get("rules") or []
        entry = next((r for r in rules if r.get("host") == host and r.get("action") == action), {})
        ok("逐动作审批：deny 压过后续 allow（仍是 deny）",
           entry.get("decision") == "deny", str(entry))
        call("POST", "/dpp/action-approvals/revoke", {"host": host, "action": action})
        rules = call("GET", "/dpp/action-approvals").get("rules") or []
        ok("逐动作审批：revoke 清掉 deny",
           not any(r.get("host") == host and r.get("action") == action for r in rules),
           str(rules[:2]))
    finally:
        try:
            call("POST", "/dpp/action-approvals/revoke", {"host": host, "action": action})
        except Exception:
            pass


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）：DPP 表单抽取要真实标签页")
        return 2
    check_action_approvals()

    server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    protocol = {
        "protocolVersion": "desire/1",
        "views": {
            "formFields": {
                "item": "form",
                "fields": {
                    "email": {"selector": "#email"},
                    "emailAttr": {"selector": "#email", "attr": "value"},
                    "plan": {"selector": "#plan"},
                    "terms": {"selector": "#terms", "prop": "checked", "type": "bool"},
                    "password": {"selector": "#password", "prop": "value"},
                },
            }
        },
    }
    try:
        installed = call("POST", "/dpp/adapters/draft", {
            "name": "forms-e2e",
            "hosts": ["127.0.0.1"],
            "pathPrefixes": ["/form"],
            "notes": "forms fixture",
            "protocolBody": protocol,
            "enabled": True,
        })
        ok("适配器已安装并启用", installed.get("ok") is True, installed)
        call("POST", "/navigate", {"url": f"http://127.0.0.1:{PORT}/form"})
        ok("fixture 就绪", wait_ready(), {})
        deadline = time.time() + 10
        protocol_state = {}
        while time.time() < deadline:
            protocol_state = call("GET", "/protocol/inspect")
            if "formFields" in json.dumps(protocol_state):
                break
            time.sleep(0.3)
        ok("协议已生效", "formFields" in json.dumps(protocol_state),
           protocol_state)

        chain = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "pageExtract", "args": {"view": "formFields"},
        }]})
        text = chain.get("text") or ""
        ok("pageExtract 成功", chain.get("ok") is True, chain)
        ok("输入框读实时值", "\"email\":\"live@example.com\"" in text, text[:600])
        ok("显式 attr 仍读属性", "\"emailAttr\":\"seed@example.com\"" in text, text[:600])
        ok("下拉默认读实时值", "\"plan\":\"pro\"" in text, text[:600])
        ok("勾选状态读 checked", "\"terms\":true" in text, text[:600])
        ok("显式 prop 读 value", "\"password\":\"\"" in text, text[:600])

        # ---- v0.9.21 ⑩：fillForm 的字段类型校验（先验值，命中就不填） ----
        bad = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "fillForm",
            "args": {"fields": [{"selector": "#email", "value": "not-an-email",
                                 "kind": "text", "type": "email"}]},
        }]})
        after_bad = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "pageExtract", "args": {"view": "formFields"},
        }]}).get("text") or ""
        bad_text = bad.get("text") or ""
        # /diag/tool-chain 的 ok 是"链跑完了"：步骤失败看文本里的 ✗ 与错误原因。
        ok("类型不符被拒、页面值不变",
           "✗" in bad_text and "expects email" in bad_text
           and "\"email\":\"live@example.com\"" in after_bad,
           bad_text[:260])

        multi = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "fillForm",
            "args": {"fields": [
                {"selector": "#tel", "value": "abc", "kind": "text", "type": "tel"},
                {"selector": "#date", "value": "2026/01/01", "kind": "text", "type": "date"},
            ]},
        }]})
        message = multi.get("text") or ""
        ok("多个类型错误一起报",
           "✗" in message and message.count("expects") == 2, message[:300])

        good = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "fillForm",
            "args": {"fields": [{"selector": "#email", "value": "new@example.com",
                                 "kind": "text", "type": "email"}]},
        }]})
        after_good = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "pageExtract", "args": {"view": "formFields"},
        }]}).get("text") or ""
        ok("类型合法时正常填入",
           good.get("ok") is True and "\"email\":\"new@example.com\"" in after_good,
           str(good)[:260] + " | " + after_good[:200])

        # v0.9.22 ⑩：DPP/Agent 的填表走同一套 page journal——批次要进页面操作账本，
        # 且账本只露选择器/类型，不露值。
        edits = call("GET", "/page/edits")
        rows = edits.get("edits") or []
        summary = " ".join((r.get("summary") or "") for r in rows)
        ok("DPP/Agent 填表进页面操作账本",
           len(rows) >= 1 and "#email" in summary, edits)
        ok("账本不露原值", "new@example.com" not in json.dumps(edits),
           json.dumps(edits, ensure_ascii=False)[:240])

        untyped = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "fillForm",
            "args": {"fields": [{"selector": "#email", "value": "plain text",
                                 "kind": "text"}]},
        }]})
        after_untyped = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "pageExtract", "args": {"view": "formFields"},
        }]}).get("text") or ""
        ok("没声明类型不校验", untyped.get("ok") is True
           and "\"email\":\"plain text\"" in after_untyped,
           str(untyped)[:200] + " | " + after_untyped[:200])
    finally:
        try:
            call("POST", "/dpp/adapters/remove", {"name": "forms-e2e"})
        except Exception:
            pass
        server.shutdown()
        server.server_close()

    failed = [name for name, good in checks if not good]
    print(f"\nDPP forms E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
