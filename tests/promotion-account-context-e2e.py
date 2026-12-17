#!/usr/bin/env python3
"""运营账号执行上下文 E2E（v0.9.35 A-07）。

覆盖：双账号绑定各自容器；会话桥 open/verify 返回 contextMode/contextReceipt 且无容器 UUID；
公共提及源走 ephemeral（不带默认窗口 Cookie），账号源带该账号容器 Cookie；停用/解绑/
不存在/跨源 fail-closed；扫描不选标签、不残留标签；零发布。
用法：python3 tests/promotion-account-context-e2e.py（run-targeted promotion-account-context）
前置：封闭实例（--data-dir）。不占前台。
"""
import html
import http.server
import json
import pathlib
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
known_tabs = {}


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"), flush=True)


def call(method, path, body=None, timeout=90):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    result = json.loads(raw) if raw else {}
    if isinstance(result, dict) and result.get("tabID") and isinstance(result.get("index"), int):
        known_tabs[result["tabID"]] = result["index"]
    return result


def tab_state():
    st = call("GET", "/state")
    tabs = [(t.get("title"), t.get("url")) for t in (st.get("tabs") or [])]
    return tabs, st.get("selected", -1)


def tab_index(tab_id):
    if tab_id in known_tabs:
        return known_tabs[tab_id]
    raise RuntimeError("tab not found: " + tab_id)


def wait_title_at(index, title, timeout=18):
    deadline = time.time() + timeout
    while time.time() < deadline:
        raw = call("POST", "/execute", {"index": index, "js": "document.title"})
        if raw.get("result") == title:
            return True
        time.sleep(.15)
    return False


def close_tab(tab_id):
    try:
        idx = tab_index(tab_id)
        call("POST", "/close-tab", {"index": idx})
    except Exception:
        pass


class Fixture(http.server.BaseHTTPRequestHandler):
    searches = []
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
        if parsed.path in ("/search", "/search-account", "/search-cross"):
            query = qs.get("q", ["ctxkeyword"])[0]
            Fixture.searches.append({"path": parsed.path, "cookie": cookie, "q": query})
            link = (f"http://127.0.0.1:{self.server.server_port}/hit?src="
                    f"{urllib.parse.quote(parsed.path)}&q={urllib.parse.quote(query)}")
            payload = (f'<!doctype html><title>{html.escape(query)} search</title>'
                       f'<a href="{html.escape(link)}">{html.escape(query)} result '
                       f'{html.escape(parsed.path)}</a>').encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            return
        who = next((c.strip()[4:] for c in cookie.split(";") if c.strip().startswith("who=")), "logged-out")
        payload = ('<!doctype html><title>Ops Context Compose</title>'
                   f'<div id="account" data-id="{html.escape(who)}">{html.escape(who)}</div><textarea></textarea>').encode()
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
    created_sources = []
    created_containers = {}
    created_tabs = []
    disabled_existing = []
    new_interactions = []
    try:
        before_ids, before_selected = tab_state()
        baseline_interactions = {i.get("id") for i in call("GET", "/promotion/state").get("interactions", [])}
        accounts = {}
        for who in ("alpha", "beta"):
            res = call("POST", "/promotion/account", {
                "platform": "V2EX", "handle": f"ctx-{who}-{suffix}"})
            account = (res.get("account") or {}).get("id") or res.get("id")
            ok(f"创建账号 {who}", bool(account), res)
            created_accounts.append(account)
            accounts[who] = account
            bound = call("POST", "/promotion/accounts/session", {
                "op": "bind", "accountID": account,
                "composerURL": origin + "/compose",
                "identitySelector": "#account", "identityAttribute": "data-id",
                "expectedIdentity": who})
            ok(f"{who} 绑定独立容器",
               bound.get("ok") is True and bool(bound.get("containerID")), bound)
            if bound.get("containerID"):
                created_containers[bound["containerID"]] = "Ops " + account[:8]
            opened = call("POST", "/promotion/accounts/session", {
                "op": "open", "accountID": account,
                "url": origin + "/login?who=" + who})
            receipt = opened.get("contextReceipt") or {}
            ok(f"{who} open 返回账号上下文收据",
               opened.get("ok") is True and opened.get("contextMode") == "account"
               and receipt.get("accountID") == account
               and receipt.get("platform") == "V2EX"
               and receipt.get("origin") == origin
               and len(str(receipt.get("bindingHash") or "")) == 12
               and "containerID" not in receipt and "cookie" not in json.dumps(receipt).lower(),
               opened)
            if opened.get("tabID"):
                created_tabs.append(opened["tabID"])
                ok(f"{who} 登录页加载完成",
                   wait_title_at(opened["index"], f"Account {who}"), opened)
                close_tab(opened["tabID"])

        a = accounts["alpha"]
        b = accounts["beta"]
        # 普通窗口/默认会话在 fixture 留下 who=default Cookie；公共扫描不得携带它。
        normal = call("POST", "/new-tab", {"url": origin + "/login?who=default"})
        if isinstance(normal.get("index"), int):
            ok("默认窗口登录页加载",
               wait_title_at(normal["index"], "Account default"), normal)
            call("POST", "/close-tab", {"index": normal["index"]})
        else:
            ok("默认窗口登录页创建", False, normal)

        listed = call("GET", "/promotion/accounts/sessions", None).get("sessions") or []
        row = next((s for s in listed if s.get("accountID") == a), {})
        ok("sessions 列表带账号上下文摘要",
           row.get("contextMode") == "account"
           and (row.get("contextReceipt") or {}).get("accountID") == a,
           row)
        verified = call("POST", "/promotion/accounts/session", {
            "op": "verify", "accountID": a})
        vreceipt = verified.get("contextReceipt") or {}
        ok("verify 回执带 contextMode/contextReceipt（无容器 UUID）",
           verified.get("ok") is True and verified.get("contextMode") == "account"
           and vreceipt.get("accountID") == a
           and "containerID" not in json.dumps(verified),
           verified)

        # 保留已有来源状态，只启用本次测试来源。
        existing_sources = call("GET", "/promotion/mentions/sources").get("sources") or []
        for s in existing_sources:
            if s.get("enabled"):
                disabled_existing.append(s["id"])
                call("POST", "/promotion/mentions/source", {"action": "toggle", "id": s["id"], "enabled": False})

        def add_source(name, url, account=None):
            res = call("POST", "/promotion/mentions/source", {
                "action": "add", "name": name, "platform": "Web", "searchURL": url})
            sid = res.get("id")
            if sid:
                created_sources.append(sid)
                if account is not None:
                    cfg = call("POST", "/promotion/mentions/source", {
                        "action": "configure", "id": sid, "accountID": account, "query": "ctxkeyword"})
                    ok(f"配置来源 {name}", cfg.get("ok") is True, cfg)
            return sid

        ephemeral_id = add_source(f"ctx-eph-{suffix}", origin + "/search?q={query}")
        account_id = add_source(f"ctx-acc-{suffix}", origin + "/search-account?q={query}", a)
        ok("创建 ephemeral 与账号来源", bool(ephemeral_id and account_id),
           (ephemeral_id, account_id))

        Fixture.searches.clear()
        before_scan_ids, before_scan_selected = tab_state()
        scanned = call("POST", "/promotion/mentions/scan", {
            "query": "ctxkeyword", "limit": 5}, timeout=120)
        ok("混合扫描成功且回执含上下文模式/来源计数",
           scanned.get("ok") is True and scanned.get("contextMode") == "mixed"
           and (scanned.get("ephemeralSources") or 0) >= 1
           and (scanned.get("accountSources") or 0) >= 1
           and scanned.get("errors") == [], scanned)
        records = [r for r in Fixture.searches if r["q"] == "ctxkeyword"]
        eph = next((r for r in records if r["path"] == "/search"), None)
        acc = next((r for r in records if r["path"] == "/search-account"), None)
        ok("公共来源走 ephemeral：未携带默认窗口 Cookie",
           eph is not None and "who=default" not in eph["cookie"]
           and "who=alpha" not in eph["cookie"], eph)
        ok("账号来源走账号容器：只带 alpha Cookie",
           acc is not None and "who=alpha" in acc["cookie"]
           and "who=beta" not in acc["cookie"] and "who=default" not in acc["cookie"],
           acc)
        after_scan_ids, after_scan_selected = tab_state()
        ok("后台扫描不选标签且关闭临时标签",
           after_scan_ids == before_scan_ids
           and after_scan_selected == before_scan_selected,
           (before_scan_ids, after_scan_ids, before_scan_selected, after_scan_selected))
        state = call("GET", "/promotion/state")
        new_interactions = [i.get("id") for i in state.get("interactions", [])
                            if i.get("id") not in baseline_interactions]
        ok("扫描登记互动台账", scanned.get("added", 0) >= 1 and len(new_interactions) >= 1,
           (scanned, new_interactions))
        again = call("POST", "/promotion/mentions/scan", {
            "query": "ctxkeyword", "limit": 5}, timeout=120)
        ok("同查询重扫去重 added=0", again.get("ok") is True and again.get("added") == 0, again)

        # 失败路径：停用账号 / 解绑账号 / 不存在账号 / 跨源。
        call("POST", "/promotion/mentions/source", {"action": "toggle", "id": ephemeral_id, "enabled": False})

        def scan_error(query):
            res = call("POST", "/promotion/mentions/scan", {"query": query, "limit": 3}, timeout=120)
            return res, " | ".join(res.get("errors") or [])

        call("POST", "/promotion/accounts/manage", {"op": "active", "id": a, "active": False})
        res, errors = scan_error("ctxdisabled")
        ok("账号停用 → fail-closed account-missing-or-inactive",
           res.get("ok") is True and res.get("scannedSources") == 0
           and "account-missing-or-inactive" in errors, res)
        call("POST", "/promotion/accounts/manage", {"op": "active", "id": a, "active": True})

        call("POST", "/promotion/accounts/session", {"op": "unbind", "accountID": a})
        res, errors = scan_error("ctxunbound")
        ok("账号解绑 → fail-closed account-session-unbound",
           res.get("scannedSources") == 0 and "account-session-unbound" in errors, res)
        # 恢复 alpha 绑定（同容器登录态不再要求，后续仅检查错误码）
        rebound = call("POST", "/promotion/accounts/session", {
            "op": "bind", "accountID": a, "composerURL": origin + "/compose",
            "identitySelector": "#account", "identityAttribute": "data-id",
            "expectedIdentity": "alpha"})
        if rebound.get("containerID"):
            created_containers[rebound["containerID"]] = "Ops " + a[:8]
        call("POST", "/promotion/mentions/source", {
            "action": "configure", "id": account_id,
            "accountID": str(uuid.uuid4())})
        res, errors = scan_error("ctxmissing")
        ok("账号不存在 → account-missing-or-inactive",
           res.get("scannedSources") == 0 and "account-missing-or-inactive" in errors, res)
        call("POST", "/promotion/mentions/source", {
            "action": "configure", "id": account_id, "accountID": a})
        cross = add_source(f"ctx-cross-{suffix}",
                           f"http://localhost:{server.server_port}/search-cross?q={{query}}", a)
        call("POST", "/promotion/mentions/source", {"action": "toggle", "id": account_id, "enabled": False})
        res, errors = scan_error("ctxcross")
        ok("账号源跨源 → account-origin-mismatch",
           res.get("scannedSources") == 0 and "account-origin-mismatch" in errors, res)
        _ = cross

        missing_open = call("POST", "/promotion/accounts/session", {"op": "open"})
        ok("缺少 accountID → account-required", missing_open.get("ok") is False
           and "account-required" in str(missing_open.get("error")), missing_open)
        ok("零公开提交请求", Fixture.posts == 0, Fixture.posts)
    finally:
        for tab in created_tabs:
            close_tab(tab)
        for sid in created_sources:
            try:
                call("POST", "/promotion/mentions/source", {"action": "remove", "id": sid})
            except Exception:
                pass
        for sid in disabled_existing:
            try:
                call("POST", "/promotion/mentions/source", {"action": "toggle", "id": sid, "enabled": True})
            except Exception:
                pass
        try:
            st = call("GET", "/promotion/state")
            for item in st.get("interactions", []):
                if item.get("id") in new_interactions:
                    call("POST", "/promotion/interaction/remove", {"id": item["id"]})
        except Exception:
            pass
        for account in created_accounts:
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
