#!/usr/bin/env python3
"""DPP Studio 动作计划与受控试跑 E2E（v0.9.35 F-05）。

覆盖：effects/审批分类；local+全 fill 试跑只填字段、不点击/提交/导航/写
localStorage；出站/click/非法步骤/模板/歧义/隐藏/缺目标/host 不匹配/不支持页/
加载中/未知动作阻断；桥只读零写、receipt 不含值；dppstudiotrial 快照。
用法：python3 tests/dpp-studio-trial-e2e.py（run-targeted dpp-studio-trial）
前置：封闭实例。不占前台、不真实发布。
"""
import html
import http.server
import json
import os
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


def execute(js):
    _, selected = tab_state()
    if not isinstance(selected, int) or selected < 0:
        return None
    return call("POST", "/execute", {"index": selected, "js": js}).get("result")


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
            payload = ('''<!doctype html><title>Studio Trial Fixture</title>
<style>#hidden { display: none; }</style>
<form method="post" action="/submit" onsubmit="window.__submits = (window.__submits||0)+1; return false;">
  <input id="title" type="text">
  <textarea id="body"></textarea>
  <input class="dup" id="dup1" type="text">
  <input class="dup" id="dup2" type="text">
  <input id="hidden" type="text" style="display:none">
  <button id="submit" type="submit" onclick="window.__clicks=(window.__clicks||0)+1">Submit</button>
</form>''').encode()
        else:
            payload = b'<!doctype html><title>Blank Fixture</title>'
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
    page_url = origin + "/compose"
    created_tabs = 0
    try:
        opened = call("POST", "/new-tab", {"url": page_url})
        created_tabs += 1
        deadline = time.time() + 15
        loaded = False
        while time.time() < deadline:
            st = call("GET", "/state")
            if any(t.get("title") == "Studio Trial Fixture" and t.get("loading") is False
                   for t in st.get("tabs") or []):
                loaded = True
                break
            time.sleep(.15)
        ok("夹具页加载", loaded)
        if not loaded:
            return 1
        # 确保夹具 tab 被选中（若已被前面步骤切走，切回来）
        st = call("GET", "/state")
        idx = next((i for i, t in enumerate(st.get("tabs") or [])
                    if t.get("title") == "Studio Trial Fixture"), None)
        if idx is None:
            return 1
        call("POST", "/switch-tab", {"index": idx})

        compose_run = json.dumps([{"fill": {"#title": "HelloFill"}}, {"fill": {"#body": "BodyFill"}}])
        publish_run = json.dumps([{"fill": {"#title": "DoNotRun"}}, {"click": "#submit"}])
        proto = {
            "protocolVersion": "desire/1", "profile": "ops",
            "actions": [
                {"name": "opsCompose", "effects": "local", "run": compose_run},
                {"name": "opsPublish", "effects": "outbound", "run": publish_run},
                {"name": "localClick", "effects": "local", "run": json.dumps([{"click": "#submit"}])},
                {"name": "mixedLocal", "effects": "local",
                 "run": json.dumps([{"fill": {"#title": "Mixed"}}, {"click": "#submit"}])},
                {"name": "multiFill", "effects": "local", "run": json.dumps([{"fill": {".dup": "X"}}])},
                {"name": "hiddenFill", "effects": "local", "run": json.dumps([{"fill": {"#hidden": "X"}}])},
                {"name": "templateFill", "effects": "local", "run": json.dumps([{"fill": {"#title": "{title}"}}])},
                {"name": "badRun", "effects": "local", "run": "not json"},
                {"name": "unknownEffects", "run": json.dumps([{"fill": {"#title": "Unknown"}}])},
            ],
        }
        base = {"protocol": proto, "name": "studio-fixture", "hosts": ["127.0.0.1"],
                "pathPrefixes": ["/compose"], "host": "127.0.0.1",
                "pageURL": page_url, "pageState": "ready"}

        def plan(action, **extra):
            body = dict(base)
            body["action"] = action
            body["targets"] = {"#title": "visible", "#body": "visible", "#submit": "visible"}
            body.update(extra)
            return call("POST", "/dpp/studio/action-plan", body)

        p = plan("opsCompose")
        ok("opsCompose 计划：local、无需审批、可试跑、planHash 16、无参数值泄露",
           p.get("ok") is True and p.get("effectsClass") == "local"
           and p.get("requiresApproval") is False and p.get("canTrialInStudio") is True
           and p.get("blockers") == [] and len(str(p.get("planHash") or "")) == 16
           and "HelloFill" not in json.dumps(p) and "BodyFill" not in json.dumps(p)
           and [s.get("selector") for s in p.get("steps") or []] == ["#title", "#body"], p)
        ok("action-plan 只读：页面未写入 localStorage/字段",
           execute("localStorage.length") == 0 and execute("document.querySelector('#title').value") == "")
        pub = plan("opsPublish")
        ok("opsPublish 计划：outbound 需审批且不可在 Studio 试跑",
           pub.get("requiresApproval") is True and pub.get("canTrialInStudio") is False
           and "effect-requires-approval" in (pub.get("blockers") or []), pub)
        unknown = plan("unknownEffects")
        ok("未知 effects → effect-unknown 且需审批",
           unknown.get("effectsClass") == "unknown" and unknown.get("requiresApproval") is True
           and "effect-unknown" in (unknown.get("blockers") or []), unknown)
        clickp = plan("localClick")
        ok("local click 步骤 → step-not-allowed-in-studio",
           clickp.get("canTrialInStudio") is False
           and "step-not-allowed-in-studio" in (clickp.get("blockers") or []), clickp)
        mixed = plan("mixedLocal")
        ok("local 混合 click → 不可试跑", mixed.get("canTrialInStudio") is False
           and "step-not-allowed-in-studio" in (mixed.get("blockers") or []), mixed)
        tmpl = plan("templateFill")
        ok("模板占位符 fill → action-run-invalid", tmpl.get("canTrialInStudio") is False
           and "action-run-invalid" in (tmpl.get("blockers") or []), tmpl)
        bad = plan("badRun")
        ok("非法 run JSON → action-run-invalid", "action-run-invalid" in (bad.get("blockers") or []), bad)
        ambiguous = plan("multiFill", targets={".dup": "ambiguous"})
        ok("目标歧义 → target-ambiguous", "target-ambiguous" in (ambiguous.get("blockers") or []), ambiguous)
        hidden = plan("hiddenFill", targets={"#hidden": "hidden"})
        ok("目标隐藏 → target-hidden", "target-hidden" in (hidden.get("blockers") or []), hidden)
        missing = plan("opsCompose", targets={})
        ok("目标缺失 → target-missing", "target-missing" in (missing.get("blockers") or []), missing)
        mismatch = plan("opsCompose", host="evil.example")
        ok("host 不匹配 → host-mismatch", "host-mismatch" in (mismatch.get("blockers") or []), mismatch)
        unsupported = plan("opsCompose", pageState="unsupported")
        ok("不支持页 → page-unsupported", "page-unsupported" in (unsupported.get("blockers") or []), unsupported)
        loading = plan("opsCompose", pageState="loading")
        ok("加载中 → page-loading", "page-loading" in (loading.get("blockers") or []), loading)
        notfound = plan("missingAction")
        ok("动作不存在 → action-not-found", "action-not-found" in (notfound.get("blockers") or []), notfound)

        # 试跑：仅 local fill-only
        tbase = {"protocol": proto, "name": "studio-fixture", "hosts": ["127.0.0.1"],
                 "pathPrefixes": ["/compose"]}
        trial = call("POST", "/dpp/studio/action-trial", {**tbase, "action": "opsCompose"}, timeout=120)
        ok("opsCompose 本地试填成功：receipt 只含 selector、不含值",
           trial.get("ok") is True and trial.get("filledSelectors") == ["#title", "#body"]
           and trial.get("planHash") == p.get("planHash")
           and "HelloFill" not in json.dumps(trial) and "BodyFill" not in json.dumps(trial), trial)
        ok("试填后字段值正确，点击/提交计数 0，localStorage 仍空，URL 未变",
           execute("document.querySelector('#title').value") == "HelloFill"
           and execute("document.querySelector('#body').value") == "BodyFill"
           and execute("window.__clicks || 0") == 0
           and execute("window.__submits || 0") == 0
           and execute("localStorage.length") == 0
           and (execute("location.href") or "").startswith(page_url), trial)
        denied = call("POST", "/dpp/studio/action-trial", {**tbase, "action": "opsPublish"}, timeout=120)
        ok("试跑出站动作被拒绝：effect-requires-approval 且非 ok",
           denied.get("ok") is False and denied.get("code") == "effect-requires-approval"
           and "DoNotRun" not in json.dumps(denied), denied)
        click_denied = call("POST", "/dpp/studio/action-trial", {**tbase, "action": "mixedLocal"}, timeout=120)
        ok("试跑混合 click 被拒绝：step-not-allowed-in-studio",
           click_denied.get("ok") is False
           and click_denied.get("code") == "step-not-allowed-in-studio", click_denied)
        click_trial = call("POST", "/dpp/studio/action-trial", {**tbase, "action": "localClick"}, timeout=120)
        ok("试跑纯 click 被拒绝且不触发点击",
           click_trial.get("ok") is False and execute("window.__clicks || 0") == 0, click_trial)
        amb_trial = call("POST", "/dpp/studio/action-trial", {**tbase, "action": "multiFill"}, timeout=120)
        ok("试跑歧义目标 → target-ambiguous 且不写入",
           amb_trial.get("ok") is False and amb_trial.get("code") == "target-ambiguous"
           and execute("document.querySelector('#dup1').value") == ""
           and execute("document.querySelector('#dup2').value") == "", amb_trial)
        hid_trial = call("POST", "/dpp/studio/action-trial", {**tbase, "action": "hiddenFill"}, timeout=120)
        ok("试跑隐藏目标 → target-hidden", hid_trial.get("ok") is False
           and hid_trial.get("code") == "target-hidden", hid_trial)
        ok("全程零点击/零提交", execute("window.__clicks || 0") == 0
           and execute("window.__submits || 0") == 0 and Fixture.posts == 0)

        # 不支持页：about:blank 新标签
        blank = call("POST", "/new-tab", {"url": "about:blank"})
        created_tabs += 1
        time.sleep(.3)
        blank_trial = call("POST", "/dpp/studio/action-trial", {**tbase, "action": "opsCompose"}, timeout=120)
        ok("about:blank → page-unsupported",
           blank_trial.get("ok") is False and blank_trial.get("code") == "page-unsupported", blank_trial)
        snap = call("GET", "/panel/snapshot?name=dppstudiotrial")
        ok("dppstudiotrial 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", "")) and os.path.getsize(snap.get("path", "")) > 1000,
           snap)
    finally:
        try:
            st = call("GET", "/state")
            # 关闭本测试打开的 tab（server origin 或 about:blank 且可能新建的）
            for i in range(len(st.get("tabs") or []) - 1, -1, -1):
                t = (st.get("tabs") or [])[i]
                url = t.get("url") or ""
                if origin in url:
                    call("POST", "/close-tab", {"index": i})
        except Exception:
            pass
        # about:blank tab：按当前 selected 关闭（若仍存在）
        try:
            _, selected = tab_state()
            if isinstance(selected, int) and selected >= 0:
                st = call("GET", "/state")
                if 0 <= selected < len(st.get("tabs") or []) and "about:blank" in ((st["tabs"][selected].get("url") or "")):
                    call("POST", "/close-tab", {"index": selected})
        except Exception:
            pass
        server.shutdown()
        server.server_close()

    passed = sum(1 for _, v in checks if v)
    print(f"\n{passed}/{len(checks)} checks passed")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
