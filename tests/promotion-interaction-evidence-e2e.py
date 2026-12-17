#!/usr/bin/env python3
"""互动上下文与回复证据闭环 E2E（v0.9.35 P-03）。

覆盖：搜索片段来源/缺作者/缺线程阻断；thread-bound 上下文/账号归属；去重
platformObjectID；唯一可见目标 fallback 填充、歧义/缺失拒绝、错账号拒绝；
DPP opsReply 填充记录 dpp-fill；页零提交；手动标记 manual-mark 永不称
platformVerified；桥拒绝伪造 dpp evidenceKind；promotionreply 快照。
用法：python3 tests/promotion-interaction-evidence-e2e.py（run-targeted promotion-interaction-evidence）
前置：封闭实例。不占前台、不自动发送公开回复。
"""
import html
import http.server
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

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


def tab_state():
    st = call("GET", "/state")
    return st.get("tabs") or [], st.get("selected", -1)


def close_selected():
    try:
        _, selected = tab_state()
        if isinstance(selected, int) and selected >= 0:
            call("POST", "/close-tab", {"index": selected})
    except Exception:
        pass


def execute(js):
    _, selected = tab_state()
    if not isinstance(selected, int) or selected < 0:
        return None
    return call("POST", "/execute", {"index": selected, "js": js}).get("result")


def wait_selected_url_contains(path, timeout=15):
    deadline = time.time() + timeout
    while time.time() < deadline:
        st = call("GET", "/state")
        selected = st.get("selected", -1)
        tabs = st.get("tabs") or []
        if isinstance(selected, int) and 0 <= selected < len(tabs):
            url = tabs[selected].get("url") or ""
            loading = tabs[selected].get("loading")
            if path in url and loading is False:
                return True
        time.sleep(.15)
    return False


class Fixture(http.server.BaseHTTPRequestHandler):
    posts = 0

    def log_message(self, *args):
        pass

    def do_POST(self):
        type(self).posts += 1
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b"posted")

    def do_GET(self):
        parsed = urllib.parse.urlsplit(self.path)
        qs = urllib.parse.parse_qs(parsed.query)
        cookie = self.headers.get("Cookie", "")
        if parsed.path == "/login":
            who = qs.get("who", ["logged-out"])[0]
            payload = (f'<!doctype html><title>Account {html.escape(who)}</title>'
                       f'<div id="account" data-id="{html.escape(who)}">{html.escape(who)}</div>').encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Set-Cookie", f"who={who}; Path=/; SameSite=Lax")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            return
        if parsed.path == "/thread":
            body = ('<!doctype html><title>Thread Fixture</title>'
                    '<form method="post" action="/submit"><textarea class="reply-input"></textarea>'
                    '<button type="submit">Send</button></form>')
        elif parsed.path == "/ambiguous":
            body = ('<!doctype html><title>Ambiguous Fixture</title>'
                    '<form method="post" action="/submit"><textarea class="reply-input"></textarea>'
                    '<textarea class="reply-input"></textarea><button type="submit">Send</button></form>')
        elif parsed.path == "/missing":
            body = ('<!doctype html><title>Missing Fixture</title>'
                    '<form method="post" action="/submit"><input name="x"><button type="submit">Send</button></form>')
        elif parsed.path == "/dpp":
            body = ('<!doctype html><title>DPP Reply Fixture</title>'
                    '<form method="post" action="/submit"><textarea id="dpp-reply"></textarea>'
                    '<button type="submit">Send</button></form>')
        else:
            who = next((c.strip()[4:] for c in cookie.split(";") if c.strip().startswith("who=")), "logged-out")
            body = (f'<!doctype html><title>Compose</title><div id="account" data-id="{html.escape(who)}">'
                    f'{html.escape(who)}</div>')
        payload = body.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated":
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = f"http://127.0.0.1:{server.server_port}"
    suffix = uuid.uuid4().hex[:8]
    created_accounts = []
    created_containers = {}
    created_interactions = []
    adapter_name = "ops-reply-fixture-" + suffix
    baseline_ids = {i.get("id") for i in call("GET", "/promotion/state").get("interactions", [])}
    baseline_tabs, _ = tab_state()
    try:
        created = call("POST", "/promotion/account", {
            "platform": "X", "handle": f"reply-{suffix}"})
        account = (created.get("account") or {}).get("id")
        created_accounts.append(account)
        ok("创建账号", bool(account), created)
        if not account:
            return 1
        other = call("POST", "/promotion/account", {
            "platform": "X", "handle": f"other-{suffix}"})
        other_id = (other.get("account") or {}).get("id")
        created_accounts.append(other_id)
        bound = call("POST", "/promotion/accounts/session", {
            "op": "bind", "accountID": account, "composerURL": origin + "/compose",
            "identitySelector": "#account", "identityAttribute": "data-id",
            "expectedIdentity": "alpha"})
        if bound.get("containerID"):
            created_containers[bound["containerID"]] = "Ops " + account[:8]
        ok("绑定账号容器", bound.get("ok") is True, bound)
        opened = call("POST", "/promotion/accounts/session", {
            "op": "open", "accountID": account, "url": origin + "/login?who=alpha"})
        ok("账号登录页打开", opened.get("ok") is True, opened)
        if opened.get("tabID"):
            deadline = time.time() + 15
            loaded = False
            idx = opened.get("index", -1)
            while time.time() < deadline:
                raw = call("POST", "/execute", {"index": idx, "js": "document.title"})
                if raw.get("result") == "Account alpha":
                    loaded = True
                    break
                time.sleep(.15)
            ok("容器登录态写入", loaded, (opened, raw))
            call("POST", "/close-tab", {"index": idx})

        def log_one(label, payload):
            res = call("POST", "/promotion/interaction", payload)
            ok(label, res.get("ok") is True and res.get("added", 0) >= 1, res)
            return res

        snippet = log_one("登记搜索片段互动", {
            "platform": "X", "author": "", "text": f"Search snippet {suffix}",
            "url": origin + "/thread", "accountID": account,
            "sourceLabel": "DuckDuckGo", "evidenceKind": "search-snippet",
            "observedAt": int(time.time())})
        state = call("GET", "/promotion/state")
        snippet_item = next((i for i in state.get("interactions") or []
                             if i.get("text") == f"Search snippet {suffix}"), None)
        ok("搜索片段持久化证据字段与作者为空（不冒充来源名）",
           snippet_item is not None and snippet_item.get("author") == ""
           and snippet_item.get("sourceLabel") == "DuckDuckGo"
           and snippet_item.get("evidenceKind") == "search-snippet"
           and snippet_item.get("accountID") == account
           and snippet_item.get("platformVerified") is False, snippet_item)
        sa = (snippet_item or {}).get("contextAssessment") or {}
        ok("搜索片段 contextAssessment：level=search-snippet、阻断准备/缺线程/缺作者",
           sa.get("level") == "search-snippet" and sa.get("canPrepare") is False
           and "missing-thread" in (sa.get("blockers") or [])
           and "missing-author" in (sa.get("blockers") or [])
           and "unverified-context" in (sa.get("warnings") or [])
           and sa.get("platformVerified") is False, sa)

        thread = log_one("登记 thread-bound 互动", {
            "platform": "X", "author": "Mia", "text": f"Thread comment {suffix}",
            "url": origin + "/thread", "threadURL": origin + "/thread",
            "platformObjectID": "comment-" + suffix, "authorHandle": "mia",
            "accountID": account, "evidenceKind": "thread-bound",
            "observedAt": int(time.time())})
        state = call("GET", "/promotion/state")
        thread_item = next((i for i in state.get("interactions") or []
                            if i.get("text") == f"Thread comment {suffix}"), None)
        thread_id = (thread_item or {}).get("id")
        ta = (thread_item or {}).get("contextAssessment") or {}
        ok("thread-bound contextAssessment：level=thread-bound、可准备可标记、无阻塞",
           thread_item is not None and ta.get("level") == "thread-bound"
           and ta.get("canPrepare") is True and ta.get("canMarkReplied") is True
           and ta.get("blockers") == [] and ta.get("platformVerified") is False, ta)

        dup = call("POST", "/promotion/interaction", {
            "platform": "X", "author": "Mia", "text": "different text " + suffix,
            "url": origin + "/thread", "accountID": account,
            "platformObjectID": "comment-" + suffix, "evidenceKind": "thread-bound"})
        ok("同 platformObjectID 重复登记被去重", dup.get("ok") is True and dup.get("added") == 0, dup)

        # fallback 填充：唯一可见 textarea
        fill = call("POST", "/promotion/interaction/reply", {
            "id": thread_id, "fill": True, "accountID": account,
            "reply": "Fallback reply fixture"}, timeout=120)
        ok("唯一可见回复框 fallback 填充成功（source=fallback、context receipt）",
           fill.get("ok") is True and fill.get("filled") is True
           and fill.get("source") == "fallback" and fill.get("code") == "fallback-fill"
           and fill.get("platformVerified") is False
           and fill.get("contextMode") == "account"
           and (fill.get("contextReceipt") or {}).get("accountID") == account, fill)
        if fill.get("ok") is True:
            ok("回复页加载为 thread fixture", wait_selected_url_contains("/thread"))
            value = execute("document.querySelector('textarea.reply-input').value")
            ok("页面对应字段填入回复文本（只填不发）", value == "Fallback reply fixture", value)
        updated = (fill.get("interaction") or {})
        ev = updated.get("replyEvidence") or {}
        ok("填充证据 fallback-fill/uniqueTarget、状态仍 pending、非平台核验",
           updated.get("status") == "pending"
           and ev.get("kind") == "fallback-fill" and ev.get("uniqueTarget") is True
           and ev.get("platformVerified") is False
           and updated.get("platformVerified") is False, updated)
        close_selected()

        # 歧义与缺失
        amb = log_one("登记歧义目标互动", {
            "platform": "X", "author": "Mia", "text": "Ambiguous " + suffix,
            "url": origin + "/ambiguous", "threadURL": origin + "/ambiguous",
            "accountID": account, "evidenceKind": "thread-bound"})
        amb_item = next((i for i in call("GET", "/promotion/state").get("interactions") or []
                         if i.get("text") == "Ambiguous " + suffix), None)
        amb_fill = call("POST", "/promotion/interaction/reply", {
            "id": (amb_item or {}).get("id"), "fill": True, "accountID": account,
            "reply": "Should not fill ambiguous"}, timeout=120)
        ok("多个可见回复框 → target-ambiguous 且不填",
           amb_fill.get("ok") is False and amb_fill.get("code") == "target-ambiguous"
           and amb_fill.get("filled") is False, amb_fill)
        if not amb_fill.get("ok"):
            wait_selected_url_contains("/ambiguous")
            vals = execute("Array.from(document.querySelectorAll('textarea')).map(t=>t.value)")
            ok("歧义页面保持空值", vals == ["", ""], vals)
        close_selected()

        missing = log_one("登记缺回复框互动", {
            "platform": "X", "author": "Mia", "text": "Missing " + suffix,
            "url": origin + "/missing", "threadURL": origin + "/missing",
            "accountID": account, "evidenceKind": "thread-bound"})
        miss_item = next((i for i in call("GET", "/promotion/state").get("interactions") or []
                          if i.get("text") == "Missing " + suffix), None)
        miss_fill = call("POST", "/promotion/interaction/reply", {
            "id": (miss_item or {}).get("id"), "fill": True, "accountID": account,
            "reply": "Should not fill missing"}, timeout=120)
        ok("无可见回复框 → target-missing 且不填",
           miss_fill.get("ok") is False and miss_fill.get("code") == "target-missing", miss_fill)
        close_selected()

        wrong = log_one("登记归属其他账号的互动", {
            "platform": "X", "author": "Mia", "text": "Wrong account " + suffix,
            "url": origin + "/thread?wrong=1", "threadURL": origin + "/thread",
            "accountID": other_id, "evidenceKind": "thread-bound"})
        wrong_item = next((i for i in call("GET", "/promotion/state").get("interactions") or []
                           if i.get("text") == "Wrong account " + suffix), None)
        wrong_fill = call("POST", "/promotion/interaction/reply", {
            "id": (wrong_item or {}).get("id"), "fill": True, "accountID": account,
            "reply": "Wrong account reply"}, timeout=120)
        ok("错账号填充 → account-mismatch（不打开默认/错误页）",
           wrong_fill.get("ok") is False and wrong_fill.get("code") == "account-mismatch", wrong_fill)

        # DPP opsReply
        adapter_body = {
            "protocolVersion": "desire/1",
            "profile": "ops",
            "actions": [{
                "name": "opsReply",
                "effects": "outbound",
                "run": "[{\"fill\":{\"#dpp-reply\":\"{text}\"}}]",
            }],
            "views": {
                "opsComments": {
                    "item": ".comment",
                    "fields": {"text": "textContent"},
                }
            },
        }
        adapter = call("POST", "/dpp/adapters/draft", {
            "name": adapter_name, "hosts": ["127.0.0.1"], "pathPrefixes": ["/dpp"],
            "enabled": True, "protocolBody": adapter_body})
        ok("注册 DPP opsReply 夹具适配包", adapter.get("ok") is True, adapter)
        dpp = log_one("登记 DPP 回复互动", {
            "platform": "X", "author": "Mia", "text": "DPP comment " + suffix,
            "url": origin + "/dpp", "threadURL": origin + "/dpp",
            "accountID": account, "evidenceKind": "thread-bound"})
        dpp_item = next((i for i in call("GET", "/promotion/state").get("interactions") or []
                         if i.get("text") == "DPP comment " + suffix), None)
        dpp_fill = call("POST", "/promotion/interaction/reply", {
            "id": (dpp_item or {}).get("id"), "fill": True, "accountID": account,
            "reply": "DPP reply fixture"}, timeout=120)
        ok("DPP opsReply 选择器填充 → source=dpp、dpp-fill、唯一目标",
           dpp_fill.get("ok") is True and dpp_fill.get("filled") is True
           and dpp_fill.get("source") == "dpp" and dpp_fill.get("selector") == "#dpp-reply"
           and dpp_fill.get("code") == "dpp-fill"
           and ((dpp_fill.get("interaction") or {}).get("replyEvidence") or {}).get("kind") == "dpp-fill",
           dpp_fill)
        if dpp_fill.get("ok"):
            wait_selected_url_contains("/dpp")
            dval = execute("document.querySelector('#dpp-reply').value")
            ok("DPP 声明字段填入回复文本", dval == "DPP reply fixture", dval)
            ok("DPP 页面无点击/提交事件", call("GET", "/state").get("guest") is False and Fixture.posts == 0)
        close_selected()

        bad_evidence = call("POST", "/promotion/interaction/reply", {
            "id": thread_id, "status": "replied", "reply": "Manual mark",
            "evidenceKind": "dpp-fill"})
        ok("桥拒绝伪造 dpp/fallback evidenceKind",
           bad_evidence.get("ok") is False and bad_evidence.get("code") == "invalid-input", bad_evidence)
        manual = call("POST", "/promotion/interaction/reply", {
            "id": thread_id, "status": "replied", "reply": "Manual mark",
            "evidenceKind": "manual", "accountID": account})
        mitem = manual.get("interaction") or {}
        mev = mitem.get("replyEvidence") or {}
        ok("手动标记 replied → manual-mark、platformVerified=false、不含核验标识",
           manual.get("ok") is True and manual.get("platformVerified") is False
           and mitem.get("status") == "replied"
           and mev.get("kind") == "manual-mark" and mev.get("platformVerified") is False
           and "platformVerified" not in json.dumps(mev.get("kind") or ""), manual)
        after_replied = (mitem.get("contextAssessment") or {})
        ok("已回复后上下文评估标 already-replied 且不可再准备",
           "already-replied" in (after_replied.get("blockers") or [])
           and after_replied.get("canPrepare") is False, after_replied)
        ignore = call("POST", "/promotion/interaction/reply", {
            "id": (amb_item or {}).get("id"), "status": "ignored"})
        ok("忽略互动也记录本地证据 kind=ignored、非平台核验",
           ignore.get("ok") is True
           and ((ignore.get("interaction") or {}).get("replyEvidence") or {}).get("kind") == "ignored",
           ignore)
        ok("零公开提交请求", Fixture.posts == 0, Fixture.posts)

        snap = call("GET", "/panel/snapshot?name=promotionreply")
        ok("promotionreply 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", "")) and os.path.getsize(snap.get("path", "")) > 1000,
           snap)
    finally:
        try:
            call("POST", "/dpp/adapters/remove", {"name": adapter_name})
        except Exception:
            pass
        try:
            st = call("GET", "/promotion/state")
            for item in st.get("interactions") or []:
                if item.get("id") not in baseline_ids:
                    call("POST", "/promotion/interaction/remove", {"id": item["id"]})
        except Exception:
            pass
        # 关闭测试期间新开的标签
        try:
            st = call("GET", "/state")
            for i in range(len(st.get("tabs") or []) - 1, -1, -1):
                t = (st.get("tabs") or [])[i]
                if t.get("url") and origin in t.get("url", ""):
                    call("POST", "/close-tab", {"index": i})
        except Exception:
            pass
        for account in created_accounts:
            if not account:
                continue
            try:
                call("POST", "/promotion/accounts/session", {"op": "unbind", "accountID": account})
                call("POST", "/promotion/accounts/manage", {"op": "remove", "id": account})
            except Exception:
                pass
        try:
            containers = call("GET", "/containers").get("containers", [])
            for container in containers:
                if container.get("id") in created_containers:
                    call("POST", "/containers/remove", {"name": container.get("name")})
        except Exception:
            pass
        server.shutdown()
        server.server_close()

    passed = sum(1 for _, v in checks if v)
    print(f"\n{passed}/{len(checks)} checks passed")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
