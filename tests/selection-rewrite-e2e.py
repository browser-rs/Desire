#!/usr/bin/env python3
"""就地改写选区 E2E（v0.9.4 件 3-1）：contenteditable/textarea 写回与撤销、
敏感输入/只读/data-desire-no-edit 拒绝、锚点过期与导航后撤销拒绝。

夹具是本地静态页（127.0.0.1:8887），不调模型（applyText 直通）。
前置：封闭实例在跑（run-targeted 起）。
用法：python3 tests/selection-rewrite-e2e.py
      （或 bash tests/run-targeted.sh selection-rewrite）
"""

import json
import pathlib
import sys
import threading
import time
import urllib.request
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
PORT = 8887
checks = []

PAGE = """<!doctype html>
<html><head><meta charset="utf-8"><title>selection rewrite fixture</title></head>
<body>
<div id="ce" contenteditable="true">The quick brown fox jumps.</div>
<textarea id="ta">Hello brave world</textarea>
<input id="pw" type="password" value="hunter2secret">
<input id="ro" type="text" value="fixed text" readonly>
<input id="otp" type="text" name="otp" value="123456">
<input id="mail" type="email" value="a@b.c">
<div id="noedit" data-desire-no-edit><input id="locked" type="text" value="no edit here"></div>
<input id="plain" type="text" value="plain text">
</body></html>"""


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def js(source, timeout=60):
    return call("POST", "/execute", {"js": source}, timeout=timeout).get("result")


def rewrite(body, timeout=60):
    return call("POST", "/selection/rewrite", body, timeout=timeout)


def undo(timeout=60):
    return call("POST", "/selection/undo", {}, timeout=timeout)


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        body = PAGE.encode("utf-8") if self.path.startswith("/selection") else b"<html><body>other</body></html>"
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def select_in_contenteditable(word):
    return js(f"""
    (function() {{
      var el = document.getElementById('ce');
      var node = el.firstChild;
      var i = node.data.indexOf({json.dumps(word)});
      if (i < 0) return null;
      var range = document.createRange();
      range.setStart(node, i);
      range.setEnd(node, i + {len(word)});
      var sel = window.getSelection();
      sel.removeAllRanges();
      sel.addRange(range);
      return node.data;
    }})()
    """)


def select_in_input(element_id, start, end, clear_selection=False):
    # 注意：对有焦点的 input 调 getSelection().removeAllRanges() 会把
    # selectionStart/End 一起清掉；可写用例不能清，拒绝用例才清。
    return js(f"""
    (function() {{
      var el = document.getElementById({json.dumps(element_id)});
      el.focus();
      if (el.setSelectionRange) el.setSelectionRange({start}, {end});
      if ({json.dumps(clear_selection)}) {{
        var sel = window.getSelection();
        if (sel) sel.removeAllRanges();
      }}
      return el.value;
    }})()
    """)


def main() -> int:
    guard_single_dev_instance()
    server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        call("POST", "/new-tab", {"url": f"http://127.0.0.1:{PORT}/selection?{uuid.uuid4().hex[:6]}"})
        deadline = time.time() + 10
        loaded = False
        while time.time() < deadline:
            url = js("location.href") or ""
            if f"127.0.0.1:{PORT}" in str(url) and js("!!document.getElementById('ce')"):
                loaded = True
                break
            time.sleep(0.3)
        ok("夹具页已加载", loaded)
        if not loaded:
            raise SystemExit(2)

        # ① contenteditable：只改选中片段 → 撤销逐字节恢复。
        before = select_in_contenteditable("brown")
        preview = rewrite({"applyText": "red", "apply": False})
        ok("contenteditable 预览返回锚点",
           preview.get("status") == "preview" and preview.get("anchor", {}).get("text") == "brown",
           preview)
        ok("applyText 不调用模型", preview.get("usedModel") is False)
        applied = rewrite({"applyText": "red", "apply": True,
                           "anchor": preview.get("anchor")})
        ok("contenteditable 写回成功", applied.get("status") == "applied", applied)
        text = js("document.getElementById('ce').textContent")
        ok("只改选中片段，其余文本不变", text == "The quick red fox jumps.", text)
        undone = undo()
        ok("contenteditable 撤销", undone.get("status") == "undone", undone)
        text = js("document.getElementById('ce').textContent")
        ok("撤销逐字节恢复", text == "The quick brown fox jumps." and before == text, text)

        # ② textarea：value 写回 + 撤销。
        select_in_input("ta", 6, 11)
        applied = rewrite({"applyText": "bold", "apply": True})
        ok("textarea 写回", applied.get("status") == "applied"
           and js("document.getElementById('ta').value") == "Hello bold world", applied)
        ok("textarea 撤销", undo().get("status") == "undone"
           and js("document.getElementById('ta').value") == "Hello brave world")

        # ③ 密码/邮箱/只读/验证码/显式禁改：一律拒绝。
        for element_id, label in (("pw", "密码框"), ("mail", "邮箱框"), ("ro", "只读框"),
                                  ("otp", "验证码字段"), ("locked", "data-desire-no-edit")):
            select_in_input(element_id, 0, 3, clear_selection=True)
            rejected = rewrite({"applyText": "x", "apply": True})
            ok(f"{label}拒绝改写",
               rejected.get("ok") is False and rejected.get("reason") == "not-editable",
               rejected)

        # ④ 锚点过期：预览后页面改了后文 → 再应用必须拒绝。
        select_in_contenteditable("brown")
        stale = rewrite({"applyText": "red", "apply": False})
        js("document.getElementById('ce').firstChild.data += ' Changed'")
        conflict = rewrite({"applyText": "red", "apply": True,
                            "anchor": stale.get("anchor")})
        ok("锚点过期拒绝应用",
           conflict.get("status") == "rejected" and conflict.get("reason") == "context-changed",
           conflict)
        js("document.getElementById('ce').firstChild.data = 'The quick brown fox jumps.'")

        # ⑤ 导航后撤销：页面会话里的撤销栈随导航消失。
        select_in_contenteditable("brown")
        ok("导航前写回成功",
           rewrite({"applyText": "red", "apply": True}).get("status") == "applied")
        call("POST", "/navigate", {"url": f"http://127.0.0.1:{PORT}/other"})
        time.sleep(1.2)
        after_nav = undo()
        ok("导航后撤销被拒绝", after_nav.get("status") == "rejected", after_nav)

        # ⑥ 普通文本框可写，但空白选区/无选区不产生锚点。
        call("POST", "/navigate", {"url": f"http://127.0.0.1:{PORT}/selection"})
        time.sleep(1.0)
        select_in_input("plain", 0, 5)
        plain_state = rewrite({"applyText": "new", "apply": True})
        plain_value = js("document.getElementById('plain').value")
        ok("普通文本框可写",
           plain_state.get("status") == "applied" and plain_value == "new text",
           f"{plain_state} value={plain_value!r}")
        js("(function(){var e=document.getElementById('plain');e.blur();"
           "var s=window.getSelection();if(s)s.removeAllRanges();})()")
        empty = rewrite({"applyText": "x", "apply": True})
        ok("无选区拒绝", empty.get("status") == "rejected", empty)
    finally:
        server.shutdown()

    passed = sum(1 for _, value in checks if value)
    print(f"\n就地改写 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
