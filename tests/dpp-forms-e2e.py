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


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）：DPP 表单抽取要真实标签页")
        return 2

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
