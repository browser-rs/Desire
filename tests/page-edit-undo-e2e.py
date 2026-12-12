#!/usr/bin/env python3
"""Agent 页面编辑撤销 E2E（v0.9.9 ③-1 / v0.9.18 ③-1）。

fillForm/type 与 contentEditable 写入前后由页面 journal 记录；undoPageEdit
还原（值/select/HTML 快照），用户改过的跳过为 conflict，导航后 journal 清空，
密码字段不记录；contentEditable 超 8KB 降级为 text-only。

前置：封闭实例（run-targeted --fresh）。
用法：python3 tests/page-edit-undo-e2e.py
（或 bash tests/run-targeted.sh page-edit-undo）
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
checks = []

PAGE = """<!DOCTYPE html><html><head><meta charset="utf-8"><title>form fixture</title></head>
<body><form>
<input id="name" name="name" value="old">
<select id="color" name="color"><option value="a">A</option><option value="b">B</option></select>
<input id="pw" name="password" type="password" value="secret">
<input id="agree" name="agree" type="checkbox">
</form><div id="editor" contenteditable="true">Original</div>
<h1>form</h1></body></html>"""


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def execute(js):
    return call("POST", "/execute", {"js": js}).get("result")


def chain(steps):
    return call("POST", "/diag/tool-chain", {"steps": steps})


def wait_page(path, timeout=15):
    deadline = time.time() + timeout
    while time.time() < deadline:
        tabs = call("GET", "/state").get("tabs") or []
        for index, tab in enumerate(tabs):
            if path in (tab.get("url") or ""):
                call("POST", "/switch-tab", {"index": index})
                if execute("document.readyState === 'complete'") is True:
                    return True
        time.sleep(0.2)
    return False


class Fixture(BaseHTTPRequestHandler):
    def do_GET(self):
        body = PAGE.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    fixture = ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
    threading.Thread(target=fixture.serve_forever, daemon=True).start()
    origin = f"http://127.0.0.1:{fixture.server_address[1]}"
    try:
        call("POST", "/agent/send", {"text": "/access full"})
        call("POST", "/new-tab", {"url": f"{origin}/form"})
        ok("表单 fixture 就绪", wait_page("/form"))
        execute("document.querySelector('#name').value='old';"
                "document.querySelector('#color').value='a';"
                "document.querySelector('#pw').value='secret'; 'ok'")

        filled = chain([{"tool": "fillForm", "args": {"fields": [
            {"selector": "#name", "value": "new"},
            {"selector": "#color", "value": "b", "kind": "select"},
            {"selector": "#pw", "value": "changed"},
        ]}}])
        ok("fillForm 写入",
           execute("document.querySelector('#name').value") == "new"
           and execute("document.querySelector('#color').value") == "b", filled.get("text"))

        undone = chain([{"tool": "undoPageEdit", "args": {}}])
        ok("undoPageEdit 还原文本/select",
           execute("document.querySelector('#name').value") == "old"
           and execute("document.querySelector('#color').value") == "a",
           undone.get("text"))
        ok("密码字段不进入 journal（保持写入值）",
           execute("document.querySelector('#pw').value") == "changed",
           undone.get("text"))

        # v0.9.19 ③-1：fill / select / setChecked 也可撤（agentToolWorld 的 journal）。
        chain([{"tool": "fill", "args": {"selector": "#name", "value": "tool-fill"}}])
        ok("fill 工具写入", execute("document.querySelector('#name').value") == "tool-fill")
        chain([{"tool": "undoPageEdit", "args": {}}])
        ok("fill 工具可撤", execute("document.querySelector('#name').value") == "old",
           str(execute("document.querySelector('#name').value")))

        chain([{"tool": "select", "args": {"selector": "#color", "value": "b"}}])
        ok("select 工具写入", execute("document.querySelector('#color').value") == "b")
        chain([{"tool": "undoPageEdit", "args": {}}])
        ok("select 工具可撤", execute("document.querySelector('#color').value") == "a",
           str(execute("document.querySelector('#color').value")))

        execute("document.querySelector('#agree').checked = false; 'ok'")
        chain([{"tool": "setChecked", "args": {"selector": "#agree", "checked": True}}])
        ok("setChecked 工具勾选", execute("document.querySelector('#agree').checked") is True)
        chain([{"tool": "undoPageEdit", "args": {}}])
        ok("setChecked 工具可撤", execute("document.querySelector('#agree').checked") is False,
           str(execute("document.querySelector('#agree').checked")))

        # 账本：页面编辑可撤销行 + 桥撤销入口。
        chain([{"tool": "fill", "args": {"selector": "#name", "value": "ledger"}}])
        actions = call("GET", "/agent/actions?limit=30").get("actions") or []
        record = next((a for a in actions
                       if a.get("kind") == "pageEdit" and a.get("canUndo")), None)
        ok("页面编辑进动作账本（可撤销）", record is not None, str(actions[:3]))
        if record:
            undone = call("POST", "/agent/actions/undo", {"id": record["id"]})
            ok("账本撤销页面编辑",
               undone.get("ok") is True
               and execute("document.querySelector('#name').value") == "old",
               str(undone)[:240])

        # contentEditable（v0.9.18 ③-1）：HTML 快照 + 冲突。
        execute("""
        __desirePageEditBegin();
        __desirePageEditRecordBefore('#editor');
        document.querySelector('#editor').innerHTML = 'Changed<div>2</div>';
        __desirePageEditEnd();
        """)
        editable_undo = call("POST", "/page/undo-edit", {"steps": 1})
        ok("contentEditable 撤销", "restored" in (editable_undo.get("result") or "")
           and "Original" in (execute("document.querySelector('#editor').innerHTML") or ""),
           editable_undo)

        execute("""
        __desirePageEditBegin();
        __desirePageEditRecordBefore('#editor');
        document.querySelector('#editor').innerHTML = 'Agent';
        __desirePageEditEnd();
        document.querySelector('#editor').innerHTML = 'User';
        """)
        editable_conflict = call("POST", "/page/undo-edit", {"steps": 1})
        ok("contentEditable 冲突不覆盖",
           "conflicts" in (editable_conflict.get("result") or "")
           and execute("document.querySelector('#editor').innerHTML") == "User",
           editable_conflict)

        execute("""
        (function(){
          var editor = document.querySelector('#editor');
          editor.innerHTML = new Array(9001).join('x');
          __desirePageEditBegin();
          __desirePageEditRecordBefore('#editor');
          editor.innerHTML = 'short';
          __desirePageEditEnd();
        })()
        """)
        large_undo = call("POST", "/page/undo-edit", {"steps": 1})
        ok("contentEditable 超 8KB 降级文本",
           "restored" in (large_undo.get("result") or "")
           and str(execute("document.querySelector('#editor').textContent.length")) == "9000",
           large_undo)

        # 用户改过字段 → 只还原未冲突的字段，并报告 conflict。
        chain([{"tool": "fillForm", "args": {"fields": [
            {"selector": "#name", "value": "agent2"},
            {"selector": "#color", "value": "b", "kind": "select"},
        ]}}])
        execute("document.querySelector('#name').value='user'")
        conflict = call("POST", "/page/undo-edit", {"steps": 1})
        result = conflict.get("result") or ""
        ok("用户改过的字段跳过并报 conflict",
           "conflicts" in result and "user" == execute("document.querySelector('#name').value")
           and execute("document.querySelector('#color').value") == "a", conflict)

        # 导航后 journal 清空。
        chain([{"tool": "fillForm", "args": {"fields": [
            {"selector": "#name", "value": "nav"},
        ]}}])
        call("POST", "/navigate", {"url": f"{origin}/other"})
        ok("导航后页面就绪", wait_page("/other"))
        cleared = call("POST", "/page/undo-edit", {"steps": 1})
        ok("导航后 journal 清空（restored=0）",
           '"restored":0' in (cleared.get("result") or ""), cleared)
    finally:
        fixture.shutdown()
        fixture.server_close()

    failed = [name for name, good in checks if not good]
    print(f"\n表单编辑撤销 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
