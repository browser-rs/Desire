#!/usr/bin/env python3
"""表单填写预览/应用/撤销 E2E（v0.9.5 件 3-1）：预览不写 DOM → 逐项确认后写入 →
撤销逐字节恢复；敏感/禁用锁定；页面改动与导航后拒绝。

前置：封闭实例（run-targeted 会带 --fresh 启动）；本脚本自起 127.0.0.1:8878
的 fixture（固定端口：WebKit 对随机高端端口偶发拒绝导航）。
用法：python3 tests/form-fill-preview-e2e.py
（或 bash tests/run-targeted.sh form-fill-preview）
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
<html><head><meta charset="utf-8"><title>Form fixture</title></head>
<body>
<form id="f">
  <label for="name">Full name</label>
  <input id="name" name="name" type="text" value="">
  <label for="bio">Bio</label>
  <textarea id="bio" name="bio">seed bio</textarea>
  <label for="plan">Plan</label>
  <select id="plan" name="plan">
    <option value="basic">Basic</option>
    <option value="pro">Pro</option>
  </select>
  <label><input id="terms" name="terms" type="checkbox"> I agree</label>
  <label><input id="size-s" type="radio" name="size" value="s" checked> S</label>
  <label><input id="size-m" type="radio" name="size" value="m"> M</label>
  <label for="password">Password</label>
  <input id="password" name="password" type="password" value="">
  <label for="otp">OTP</label>
  <input id="otp" name="otp" autocomplete="one-time-code" value="">
  <label for="locked">Locked</label>
  <input id="locked" name="locked" type="text" value="fixed" disabled>
  <input type="hidden" name="csrf" value="tok">
  <input id="file" type="file">
  <button type="submit">Submit</button>
</form>
<script>
  window.__submitCount = 0;
  document.getElementById('f').addEventListener('submit', function (e) {
    e.preventDefault();
    window.__submitCount += 1;
  });
</script>
</body></html>
"""


PAGE2 = """<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>Step two</title></head>
<body>
<form id="f2">
  <label for="name">Full name</label>
  <input id="name" name="name" type="text" value="">
  <label for="email">Email</label>
  <input id="email" name="email" type="text" value="">
  <label for="plan">Plan</label>
  <select id="plan" name="plan">
    <option value="basic">Basic</option>
    <option value="pro">Pro</option>
  </select>
  <label><input id="terms" name="terms" type="checkbox"> I agree</label>
  <label><input id="size-s" type="radio" name="size" value="s"> S</label>
  <label><input id="size-m" type="radio" name="size" value="m"> M</label>
  <label for="password">Password</label>
  <input id="password" name="password" type="password" value="">
</form>
</body></html>
"""


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req, timeout=60) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def js(expr):
    return call("POST", "/execute", {"js": expr}).get("result")


def wait_ready(selector: str = "#name", timeout: float = 15.0) -> bool:
    probe = ("document.readyState === 'complete' && !!document.querySelector(%s)"
             " && typeof window.__desireFormCapture === 'function'") % json.dumps(selector)
    for _ in range(int(timeout * 5)):
        try:
            if js(probe) is True:
                return True
        except Exception:
            pass
        time.sleep(0.2)
    return False


def snapshot():
    raw = js("""JSON.stringify({
      name: document.querySelector('#name').value,
      bio: document.querySelector('#bio').value,
      plan: document.querySelector('#plan').value,
      terms: document.querySelector('#terms').checked,
      size: (document.querySelector('input[name=size]:checked') || {}).value || '',
      password: document.querySelector('#password').value,
      locked: document.querySelector('#locked').value,
      submit: window.__submitCount
    })""")
    try:
        return json.loads(raw)
    except Exception:
        return {}


def field_by(fields, name=None, label=None):
    for field in fields:
        if name is not None and field.get("name") == name:
            return field
        if label is not None and (field.get("label") or "").lower() == label.lower():
            return field
    return None


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith("/page"):
            body = PAGE.encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path.startswith("/step2"):
            body = PAGE2.encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path.startswith("/other"):
            body = b"<html><body><p>other page</p></body></html>"
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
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
        print("✗ 需要封闭实例（--data-dir）：表单预览 E2E 要驱动真实标签页")
        return 2

    server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    page = f"http://127.0.0.1:{PORT}/page"
    try:
        call("POST", "/navigate", {"url": page})
        ok("fixture 就绪", wait_ready(), snapshot())
        baseline = snapshot()
        ok("fixture 加载", baseline.get("bio") == "seed bio"
           and baseline.get("plan") == "basic" and baseline.get("size") == "s", baseline)

        # 1) 预览：只读采集 + 建议值；敏感/禁用锁定。
        preview = call("POST", "/forms/preview", {"fields": [
            {"selector": "#name", "value": "Ada"},
            {"selector": "#bio", "value": "new bio"},
            {"selector": "input[name=plan]", "value": "pro"},
            {"label": "I agree", "value": "", "checked": True},
            {"label": "M", "value": "", "checked": True},
            {"selector": "#password", "value": "hunter2"},
            {"label": "OTP", "value": "123456"},
        ]})
        ok("预览成功", preview.get("ok") is True, preview)
        draft_id = preview.get("draftID")
        fingerprint = preview.get("fingerprint")
        ok("预览带 draftID + 指纹", bool(draft_id) and bool(fingerprint), preview)
        fields = preview.get("fields", [])
        name_field = field_by(fields, name="name")
        password_field = field_by(fields, name="password")
        otp_field = field_by(fields, name="otp")
        locked_field = field_by(fields, name="locked")
        ok("文本字段建议值", name_field and name_field.get("suggestedValue") == "Ada"
           and name_field.get("enabled") is True, name_field)
        ok("密码字段灰显", password_field and password_field.get("sensitive") is True
           and password_field.get("enabled") is False, password_field)
        ok("OTP 字段灰显", otp_field and otp_field.get("sensitive") is True, otp_field)
        ok("禁用字段灰显", locked_field and locked_field.get("disabled") is True
           and locked_field.get("enabled") is False, locked_field)
        ok("隐藏/文件/提交按钮不入候选",
           not any(f.get("kind") in ("hidden", "file", "submit") for f in fields), fields)
        ok("单选按钮两枚都在", len([f for f in fields if f.get("kind") == "radio"]) == 2, fields)

        # 2) 预览不写 DOM。
        ok("预览不改 DOM", snapshot() == baseline, snapshot())

        # 2b) 工具链：previewFormFill 建草稿 → 应用 → 撤销（模型可走的真实路径）。
        chain = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "previewFormFill",
            "args": {"fields": [{"selector": "#name", "value": "Tool Ada"}]},
        }]})
        ok("工具 previewFormFill 成功",
           chain.get("ok") is True and "Preview ready" in (chain.get("text") or ""),
           chain)
        tool_draft = call("GET", "/forms/draft").get("draft") or {}
        tool_name = next((f for f in tool_draft.get("fields", [])
                          if f.get("name") == "name"), None)
        ok("工具草稿带建议值", tool_name and tool_name.get("suggestedValue") == "Tool Ada",
           tool_name)
        tool_apply = call("POST", "/forms/apply", {
            "draftID": tool_draft.get("draftID"),
            "fingerprint": tool_draft.get("fingerprint"),
        })
        ok("工具草稿可应用", tool_apply.get("ok") is True
           and tool_apply.get("applied") == 1, tool_apply)
        ok("工具填写生效", snapshot().get("name") == "Tool Ada", snapshot())
        tool_undo = call("POST", "/forms/undo", {"draftID": tool_draft.get("draftID")})
        ok("工具填写可撤销", tool_undo.get("ok") is True and snapshot().get("name") == "",
           (tool_undo, snapshot()))

        # 工具路径替换了草稿：重开主预览，后面按新 draft/fingerprint 应用。
        preview = call("POST", "/forms/preview", {"fields": [
            {"selector": "#name", "value": "Ada"},
            {"selector": "#bio", "value": "new bio"},
            {"selector": "input[name=plan]", "value": "pro"},
            {"label": "I agree", "value": "", "checked": True},
            {"label": "M", "value": "", "checked": True},
            {"selector": "#password", "value": "hunter2"},
            {"label": "OTP", "value": "123456"},
        ]})
        ok("重开主预览", preview.get("ok") is True, preview)
        draft_id = preview.get("draftID")
        fingerprint = preview.get("fingerprint")

        # 3) 应用：关掉 bio、改 name、其余沿用建议；密码无法写入。
        applied = call("POST", "/forms/apply", {
            "draftID": draft_id,
            "fingerprint": fingerprint,
            "fields": [
                {"id": name_field["id"], "enabled": True, "value": "Ada Lovelace"},
                {"id": field_by(fields, name="bio")["id"], "enabled": False,
                 "value": "new bio"},
            ],
        })
        ok("应用成功", applied.get("ok") is True, applied)
        ok("应用 4 项（name/plan/terms/radio）", applied.get("applied") == 4, applied)
        ok("应用后可撤销", applied.get("canUndo") is True, applied)
        after = snapshot()
        ok("name 改值生效", after.get("name") == "Ada Lovelace", after)
        ok("关掉的 bio 没写", after.get("bio") == "seed bio", after)
        ok("select 写入 pro", after.get("plan") == "pro", after)
        ok("checkbox 勾选", after.get("terms") is True, after)
        ok("radio 切到 M", after.get("size") == "m", after)
        ok("密码保持为空", after.get("password") == "", after)
        ok("禁用字段未写", after.get("locked") == "fixed", after)
        ok("没有提交表单", after.get("submit") == 0, after)

        # 4) 撤销：整批恢复（含被顶掉的 radio 兄弟项）。
        undone = call("POST", "/forms/undo", {"draftID": draft_id})
        ok("撤销成功", undone.get("ok") is True, undone)
        restored = snapshot()
        ok("撤销后逐字段恢复", restored == baseline, {"restored": restored, "baseline": baseline})
        ok("撤销后没有提交", restored.get("submit") == 0, restored)
        ok("撤销后不可再撤销", undone.get("canUndo") is False, undone)

        # 5) 预览后字段被改：按行拒绝，不覆盖用户的新值。
        preview2 = call("POST", "/forms/preview", {"fields": [
            {"selector": "#name", "value": "Grace"},
        ]})
        ok("第二次预览成功", preview2.get("ok") is True, preview2)
        js("document.querySelector('#name').value = 'manual'")
        stale = call("POST", "/forms/apply", {
            "draftID": preview2.get("draftID"),
            "fingerprint": preview2.get("fingerprint"),
        })
        ok("字段改动后应用 0 项", stale.get("applied") == 0, stale)
        ok("字段改动后拒绝计数", stale.get("rejected") == 1, stale)
        ok("用户手改的值未被覆盖", snapshot().get("name") == "manual", snapshot())

        # 6) 导航后 apply/undo 都拒绝（草稿属于旧页面）。
        preview3 = call("POST", "/forms/preview", {"fields": [
            {"selector": "#name", "value": "Ada"},
        ]})
        call("POST", "/navigate", {"url": f"http://127.0.0.1:{PORT}/other"})
        wait_ready("#name", timeout=6.0)
        moved = call("POST", "/forms/apply", {
            "draftID": preview3.get("draftID"),
            "fingerprint": preview3.get("fingerprint"),
        })
        ok("导航后 apply 拒绝", moved.get("ok") is False
           and "navigat" in (moved.get("message") or "").lower(), moved)
        undo_moved = call("POST", "/forms/undo", {"draftID": preview3.get("draftID")})
        ok("导航后 undo 拒绝", undo_moved.get("ok") is False, undo_moved)

        # 7) 指纹不符：整体拒绝。
        call("POST", "/navigate", {"url": page})
        ok("返回 fixture", wait_ready())
        preview4 = call("POST", "/forms/preview", {"fields": []})
        bad = call("POST", "/forms/apply", {
            "draftID": preview4.get("draftID"),
            "fingerprint": "deadbeef",
        })
        ok("指纹不符拒绝", bad.get("ok") is False, bad)

        # 8) 多步表单值携带（v0.9.6 件 ③-1）：第一步应用过的非敏感值在第二步
        #    预览时自动带出并标记 source=memory；新标签页不继承；撤销后不再携带。
        step1 = call("POST", "/forms/preview", {"fields": [
            {"selector": "#name", "value": "Ada Lovelace"},
            {"selector": "input[name=plan]", "value": "pro"},
            {"label": "I agree", "value": "", "checked": True},
            {"label": "M", "value": "", "checked": True},
            {"selector": "#password", "value": "hunter2"},
        ]})
        ok("多步：第一步预览", step1.get("ok") is True, step1)
        step1_apply = call("POST", "/forms/apply", {
            "draftID": step1.get("draftID"),
            "fingerprint": step1.get("fingerprint"),
        })
        ok("多步：第一步应用", step1_apply.get("ok") is True
           and step1_apply.get("applied") == 4, step1_apply)

        step2_url = f"http://127.0.0.1:{PORT}/step2"
        call("POST", "/navigate", {"url": step2_url})
        ok("多步：第二步就绪", wait_ready(), snapshot())
        step2 = call("POST", "/forms/preview", {"fields": []})
        step2_fields = step2.get("fields", [])
        ok("多步：第二步预览成功", step2.get("ok") is True, step2)
        s2_name = field_by(step2_fields, name="name")
        s2_plan = field_by(step2_fields, name="plan")
        s2_terms = field_by(step2_fields, name="terms")
        s2_email = field_by(step2_fields, name="email")
        s2_password = field_by(step2_fields, name="password")
        radios = [f for f in step2_fields if f.get("kind") == "radio"]
        radio_m = next((f for f in radios if f.get("suggestedChecked") is True), None)
        ok("多步：文本值携带", s2_name and s2_name.get("suggestedValue") == "Ada Lovelace"
           and s2_name.get("source") == "memory", s2_name)
        ok("多步：下拉值携带", s2_plan and s2_plan.get("suggestedValue") == "pro"
           and s2_plan.get("source") == "memory", s2_plan)
        ok("多步：勾选状态携带", s2_terms and s2_terms.get("suggestedChecked") is True
           and s2_terms.get("source") == "memory", s2_terms)
        ok("多步：单选只带选中项", len(radios) == 2 and radio_m is not None
           and sum(1 for f in radios if f.get("suggestedChecked") is True) == 1
           and radio_m.get("source") == "memory", radios)
        ok("多步：未应用字段不携带", s2_email and s2_email.get("enabled") is False
           and s2_email.get("source") == "none", s2_email)
        ok("多步：密码永不携带", s2_password and s2_password.get("sensitive") is True
           and s2_password.get("enabled") is False, s2_password)

        # 新标签页不继承记忆（tab 作用域）；它也会替换全局草稿，所以先做这一步。
        call("POST", "/new-tab", {"url": step2_url})
        ok("多步：新标签页就绪", wait_ready(), {})
        fresh = call("POST", "/forms/preview", {"fields": []})
        fresh_name = field_by(fresh.get("fields", []), name="name")
        ok("多步：新标签页无记忆", fresh.get("ok") is True and fresh_name
           and fresh_name.get("enabled") is False and fresh_name.get("source") == "none",
           fresh_name)
        call("POST", "/close-tab", {})
        time.sleep(0.5)
        ok("多步：回到第二步", wait_ready(), {})

        # 回到原标签页重新预览（仍带记忆）并应用。
        step2b = call("POST", "/forms/preview", {"fields": []})
        ok("多步：重新预览仍携带",
           (field_by(step2b.get("fields", []), name="name") or {}).get("source") == "memory",
           step2b.get("fields"))
        step2_apply = call("POST", "/forms/apply", {
            "draftID": step2b.get("draftID"),
            "fingerprint": step2b.get("fingerprint"),
        })
        ok("多步：第二步应用", step2_apply.get("ok") is True
           and step2_apply.get("applied") == 4, step2_apply)
        page2_state = js("""JSON.stringify({
          name: document.querySelector('#name').value,
          email: document.querySelector('#email').value,
          plan: document.querySelector('#plan').value,
          terms: document.querySelector('#terms').checked,
          size: (document.querySelector('input[name=size]:checked') || {}).value || '',
          password: document.querySelector('#password').value
        })""")
        s2 = json.loads(page2_state or "{}")
        ok("多步：第二步值写入", s2.get("name") == "Ada Lovelace"
           and s2.get("plan") == "pro" and s2.get("terms") is True
           and s2.get("size") == "m" and s2.get("password") == "", s2)

        # 撤销第二步后，这一步记下的值也被移除（下一步不再携带）。
        undone2 = call("POST", "/forms/undo", {"draftID": step2b.get("draftID")})
        ok("多步：第二步可撤销", undone2.get("ok") is True, undone2)
        after_undo = call("POST", "/forms/preview", {"fields": []})
        after_name = field_by(after_undo.get("fields", []), name="name")
        ok("多步：撤销后不再携带", after_undo.get("ok") is True and after_name
           and after_name.get("enabled") is False and after_name.get("source") == "none",
           after_name)
    finally:
        server.shutdown()
        server.server_close()

    passed = sum(1 for _, value in checks if value)
    print(f"\n表单预览 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
