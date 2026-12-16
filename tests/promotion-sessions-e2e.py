#!/usr/bin/env python3
"""Hermetic account isolation + guarded composer preparation. No public posting."""
import html
import http.server
import json
import pathlib
import sys
import threading
import time
import urllib.parse
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance

BASE = "http://127.0.0.1:8799"
OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
created_accounts = []
created_posts = []
created_containers = {}
known_tabs = {}
adapter_name = "ops-session-fixture-" + uuid.uuid4().hex[:8]
profile_name = "ops-fixture-" + uuid.uuid4().hex


def call(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"})
    with OPENER.open(req, timeout=60) as response:
        result = json.load(response)
        if isinstance(result, dict) and result.get("tabID") and isinstance(result.get("index"), int):
            known_tabs[result["tabID"]] = result["index"]
        return result


def check(label, cond, detail=""):
    checks.append(bool(cond))
    print(("✓ " if cond else "✗ ") + label + ("" if cond else " " + str(detail)), flush=True)


class Fixture(http.server.BaseHTTPRequestHandler):
    submissions = 0

    def log_message(self, *args):
        pass

    def do_POST(self):
        type(self).submissions += 1
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b"published")

    def do_GET(self):
        parsed = urllib.parse.urlsplit(self.path)
        params = urllib.parse.parse_qs(parsed.query)
        cookie = self.headers.get("Cookie", "")
        who = next((c.strip()[4:] for c in cookie.split(";") if c.strip().startswith("who=")), "logged-out")
        if parsed.path == "/redirect":
            self.send_response(302)
            self.send_header("Location", f"http://localhost:{self.server.server_port}/compose")
            self.end_headers()
            return
        if parsed.path == "/login":
            who = params.get("who", ["logged-out"])[0]
        body_field = "" if parsed.path == "/missing" else '<textarea name="content"></textarea>'
        if parsed.path == "/ambiguous":
            body_field += '<textarea name="content"></textarea>'
        if parsed.path == "/dpp":
            fields = '<section id="editor"><input class="headline"><textarea class="article"></textarea></section>'
        else:
            fields = '<input name="title">' + body_field
        script = ""
        if parsed.path == "/rewrite":
            script = '<script>document.querySelector("textarea").addEventListener("input",e=>e.target.value="changed");</script>'
        hidden = ' style="visibility:hidden"' if parsed.path == '/hidden' else ''
        payload = ('<!doctype html><title>Ops Fixture</title><div id="account"' + hidden + ' data-id="' + html.escape(who, quote=True)
                   + '">' + html.escape(who) + '</div><form method="post" action="/publish">' + fields
                   + '<button type="submit">Publish</button></form>' + script).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        if parsed.path == "/login":
            self.send_header("Set-Cookie", f"who={who}; Path=/; SameSite=Lax")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


def tab_index(tab_id):
    if tab_id in known_tabs:
        return known_tabs[tab_id]
    for t in call("GET", "/state").get("tabs", []):
        if t.get("id") == tab_id:
            return t["index"]
    raise RuntimeError("fixture tab not found: " + tab_id)


def execute(tab_id, js):
    return call("POST", "/execute", {"index": tab_index(tab_id), "js": js}).get("result")


def wait_tab(tab_id):
    deadline = time.time() + 15
    while time.time() < deadline:
        try:
            if execute(tab_id, "document.title") == "Ops Fixture":
                return
        except Exception:
            pass
        time.sleep(.15)
    raise RuntimeError("fixture not loaded")


def main():
    if not guard_single_dev_instance():
        return 3
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = f"http://127.0.0.1:{server.server_port}"
    try:
        for who in ["alpha", "beta"]:
            account = call("POST", "/promotion/account", {"platform": "V2EX", "handle": who + '-' + uuid.uuid4().hex[:6]})["account"]["id"]
            created_accounts.append(account)
            result = call("POST", "/promotion/accounts/session", {
                "op": "bind", "accountID": account, "composerURL": origin + "/compose",
                "identitySelector": "#account", "identityAttribute": "data-id", "expectedIdentity": who})
            check(who + " binding created", result.get("ok"), result)
            if result.get("containerID"):
                created_containers[result["containerID"]] = "Ops " + account[:8]
            opened = call("POST", "/promotion/accounts/session", {"op": "open", "accountID": account, "url": origin + "/login?who=" + who})
            check(who + " account session opens", opened.get("ok"), opened)
            wait_tab(opened["tabID"])
        a, b = created_accounts
        call("POST", "/profiles/add", {"name": profile_name})
        call("POST", "/profiles/active", {"name": profile_name})
        check("test uses a nondefault window profile", call("GET", "/profiles/active").get("profileDataStore") == "custom")
        sessions = call("GET", "/promotion/accounts/sessions")["sessions"]
        selected = [s for s in sessions if s["accountID"] in created_accounts]
        check("two accounts have distinct containers", len({s["containerID"] for s in selected}) == 2)
        check("bindings are not claimed verified", all(s["verification"] == "not-checked" for s in selected))
        check("bindings contain no cookies/passwords", all("cookies" not in s and "password" not in s for s in selected))
        post = call("POST", "/promotion/post", {"platform": "V2EX", "title": "Fixture title", "body": "Fixture body", "status": "draft"})["id"]
        created_posts.append(post)

        def prepare(account=None, path=None):
            payload = {"id": post}
            if account:
                payload["accountID"] = account
            if path:
                payload["composerURL"] = origin + path
            return call("POST", "/promotion/publish/prepare", payload)

        check("missing account fails closed", prepare().get("code") == "account-required")
        for account, who in [(a, "alpha"), (b, "beta")]:
            result = prepare(account)
            check(who + " preparation identity and readback verified", result.get("ok") and result.get("identityVerified"), result)
            check(who + " isolated login cookie", execute(result["tabID"], "document.querySelector('#account').getAttribute('data-id')") == who)
            check(who + " body readback", execute(result["tabID"], "document.querySelector('textarea').value") == "Fixture body")
        hidden = prepare(a, "/hidden")
        check("hidden identity rejected", hidden.get("code") == "account-identity-mismatch", hidden)
        check("hidden identity causes no field writes", execute(hidden["tabID"], "document.querySelector('input').value") == "")
        bad = prepare(a, "/missing")
        check("missing body rejects partial preparation", not bad.get("ok") and bad.get("code") == "composer-fields-missing-or-ambiguous", bad)
        check("missing body does not fill title", execute(bad["tabID"], "document.querySelector('input').value") == "")
        bad = prepare(a, "/ambiguous")
        check("ambiguous body rejects", not bad.get("ok"), bad)
        check("ambiguous fields do not fill title", execute(bad["tabID"], "document.querySelector('input').value") == "")
        bad = prepare(a, "/rewrite")
        check("event handler rewrite is detected", bad.get("code") == "composer-readback-mismatch", bad)
        bad = prepare(a, "/redirect")
        check("cross-origin redirect rejected", not bad.get("ok"), bad)
        refused = call("POST", "/promotion/accounts/session", {"op": "open", "accountID": a, "url": "https://example.com"})
        check("cross-origin open rejected", not refused.get("ok"))
        # Change the logged-in identity in A only; B must still be usable.
        switched = call("POST", "/promotion/accounts/session", {"op": "open", "accountID": a, "url": origin + "/login?who=wrong"})
        wait_tab(switched["tabID"])
        bad = prepare(a)
        check("wrong logged-in identity blocks filling", bad.get("code") == "account-identity-mismatch", bad)
        check("wrong account title remains empty", execute(bad["tabID"], "document.querySelector('input').value") == "")
        check("other account remains usable", prepare(b).get("ok"))
        drafted = call("POST", "/dpp/adapters/draft", {"name": adapter_name, "hosts": ["127.0.0.1"], "pathPrefixes": ["/dpp"], "enabled": True,
            "protocolBody": {"protocolVersion": "desire/1", "profile": "ops", "views": {"opsComposer": {"item": "#editor", "fields": {"title": ".headline", "body": ".article"}}}}})
        check("DPP fixture adapter accepted", drafted.get("ok"), drafted)
        result = prepare(b, "/dpp")
        check("DPP composer declarations used", result.get("ok") and result.get("adapterMode") == "dpp-composer", result)
        if result.get("ok"):
            check("DPP non-generic fields filled", execute(result["tabID"], "document.querySelector('.article').value") == "Fixture body")
        state = call("GET", "/promotion/state")
        all_posts = state.get("posts", [])
        check("preparation does not mark published", any(p["id"] == post and p["status"] == "draft" for p in all_posts))
        check("no public submit request", Fixture.submissions == 0)
        call("POST", "/promotion/accounts/session", {"op": "unbind", "accountID": b})
        check("unbound account blocked", prepare(b).get("code") == "account-session-unbound")
        print(f"promotion-sessions: {sum(checks)}/{len(checks)}", flush=True)
        return 0 if all(checks) else 1
    finally:
        call("POST", "/profiles/active", {"name": ""})
        call("POST", "/profiles/remove", {"name": profile_name})
        call("POST", "/dpp/adapters/remove", {"name": adapter_name})
        for post in created_posts:
            call("POST", "/promotion/post/remove", {"id": post})
        for account in created_accounts:
            call("POST", "/promotion/account/remove", {"id": account})
        current_containers = call("GET", "/containers").get("containers", [])
        for container in current_containers:
            if container.get("id") in created_containers and container.get("name") == created_containers[container["id"]]:
                call("POST", "/containers/remove", {"name": container["name"]})
        server.shutdown()
        server.server_close()


if __name__ == "__main__":
    raise SystemExit(main())
