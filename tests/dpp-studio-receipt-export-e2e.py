#!/usr/bin/env python3
"""Studio 回执脱敏审核包导出 E2E（v0.9.38 F-09）。

覆盖：成功/阻断本地执行生成脱敏回执历史 → 导出 receipts.json/receipts.md/
manifest.json；JSON 白名单键/无哨兵值/platformVerified=false；manifest 字节/
SHA-256 与磁盘一致；第二次同目标 output-exists；清空历史后 history-empty；
导出不改历史；快照 PNG。
用法：python3 tests/dpp-studio-receipt-export-e2e.py（run-targeted dpp-studio-receipt-export）
前置：封闭实例。不占前台、不联网外站、不提交表单。
"""
import hashlib
import http.server
import json
import os
import pathlib
import shutil
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request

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


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


class Fixture(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        payload = ('''<!doctype html><title>Receipt Export Fixture</title>
<form method="post" action="/submit">
  <input id="title" type="text">
  <select id="range"><option value="1d">1d</option><option value="7d">7d</option></select>
  <button id="refresh" type="button" onclick="window.__clicks=(window.__clicks||0)+1; this.setAttribute('data-clicked','1');">Refresh</button>
</form>''').encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def do_POST(self):
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b"ok")


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = f"http://127.0.0.1:{server.server_port}"
    page_url = origin + "/compose?token=QUERYSECRET#frag"
    tab_index = None
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-f09-export-"))
    try:
        call("POST", "/dpp/studio/executions/clear", {"confirm": True})
        call("POST", "/new-tab", {"url": page_url})
        deadline = time.time() + 15
        loaded = False
        while time.time() < deadline:
            st = call("GET", "/state")
            if any(t.get("title") == "Receipt Export Fixture" for t in st.get("tabs") or []):
                loaded = True
                break
            time.sleep(.15)
        ok("夹具页加载", loaded)
        if not loaded:
            return 1
        st = call("GET", "/state")
        tab_index = next((i for i, t in enumerate(st.get("tabs") or [])
                          if t.get("title") == "Receipt Export Fixture"), None)
        if tab_index is None:
            return 1
        call("POST", "/switch-tab", {"index": tab_index})
        proto = {
            "protocolVersion": "desire/1", "profile": "ops",
            "actions": [
                {"name": "opsRefresh", "effects": "local",
                 "run": json.dumps([
                     {"fill": {"#title": "SECRET-VALUE-123"}},
                     {"select": {"#range": "7d"}},
                     {"click": "#refresh"},
                 ]),
                 "success": "#refresh[data-clicked='1']"},
            ],
        }
        base = {"protocol": proto, "name": "receipt-export-fixture",
                "hosts": ["127.0.0.1"], "pathPrefixes": ["/compose"],
                "action": "opsRefresh"}
        prep = call("POST", "/dpp/studio/action-prepare", base)
        approved = call("POST", "/dpp/studio/action-approve",
                        {**base, "planHash": prep.get("planHash"), "confirm": True})
        ticket = (approved.get("ticket") or {}).get("id")
        executed = call("POST", "/dpp/studio/action-execute", {"ticketID": ticket})
        replay = call("POST", "/dpp/studio/action-execute", {"ticketID": ticket})
        history = call("GET", "/dpp/studio/executions")
        total_before = history.get("total", 0)
        ok("夹具：生成成功 + ticket-consumed 阻断两条回执",
           executed.get("ok") is True and replay.get("ok") is False
           and total_before >= 2, (executed, replay, total_before))

        while time.time() % 1 > 0.2:
            time.sleep(0.02)
        exported = call("POST", "/dpp/studio/executions/export", {"directory": str(work)})
        folder = pathlib.Path(exported.get("folderPath") or "")
        ok("导出审核包：新目录含 receipts.json/md/manifest.json",
           exported.get("ok") is True and folder.is_dir()
           and (folder / "receipts.json").is_file()
           and (folder / "receipts.md").is_file()
           and (folder / "manifest.json").is_file()
           and exported.get("receiptCount") == total_before, exported)
        if not folder.is_dir():
            return 1
        envelope = json.loads((folder / "receipts.json").read_text())
        receipts = envelope.get("receipts") or []
        allowed_top = {"id", "actionName", "host", "pagePath", "planHash", "startedAt",
                       "finishedAt", "ok", "postcondition", "stepCount", "okSteps",
                       "failedSteps", "platformVerified", "ticketID", "code", "steps"}
        allowed_step = {"index", "op", "selector", "status", "code"}
        all_top = set()
        all_step = set()
        for r in receipts:
            all_top.update(r.keys())
            for s in r.get("steps") or []:
                all_step.update(s.keys())
        raw = (folder / "receipts.json").read_text() + (folder / "receipts.md").read_text()
        ok("receipts.json schema/count/platformVerified 且仅白名单键",
           envelope.get("schema") == "dpp-studio-receipts-export/1"
           and envelope.get("count") == len(receipts) == total_before
           and envelope.get("platformVerified") is False
           and all_top <= allowed_top and all_step <= allowed_step
           and not ({"value", "fillValue"} & all_step), envelope)
        ok("导出包不泄露填充值/URL query 哨兵",
           "SECRET-VALUE-123" not in raw and "QUERYSECRET" not in raw
           and "token=QUERYSECRET" not in raw, raw[:300])
        ok("receipts.md 含动作/结果/步骤且声明 platformVerified false",
           "opsRefresh" in (folder / "receipts.md").read_text()
           and "ticket-consumed" in (folder / "receipts.md").read_text()
           and "#refresh" in (folder / "receipts.md").read_text()
           and "platformVerified: false" in (folder / "receipts.md").read_text())
        manifest = json.loads((folder / "manifest.json").read_text())
        files = {f.get("path"): f for f in manifest.get("files") or []}
        ok("manifest 字节/SHA-256 与磁盘一致",
           manifest.get("schema") == "dpp-studio-receipts-pack/1"
           and manifest.get("count") == total_before
           and manifest.get("platformVerified") is False
           and files.get("receipts.json", {}).get("bytes") == (folder / "receipts.json").stat().st_size
           and files.get("receipts.json", {}).get("sha256") == sha(folder / "receipts.json")
           and files.get("receipts.md", {}).get("bytes") == (folder / "receipts.md").stat().st_size
           and files.get("receipts.md", {}).get("sha256") == sha(folder / "receipts.md"), manifest)

        again = call("POST", "/dpp/studio/executions/export", {"directory": str(work)})
        ok("同秒重复导出同目录 → output-exists（不覆盖）",
           again.get("ok") is False and again.get("code") == "output-exists", again)
        ok("导出后回执历史条数不变",
           call("GET", "/dpp/studio/executions").get("total") == total_before)

        absent_dir = call("POST", "/dpp/studio/executions/export",
                          {"directory": str(work / "missing")})
        missing_arg = call("POST", "/dpp/studio/executions/export", {})
        ok("不存在目录/缺参数 → invalid-input",
           absent_dir.get("code") == "invalid-input" and missing_arg.get("code") == "invalid-input",
           (absent_dir, missing_arg))
        call("POST", "/dpp/studio/executions/clear", {"confirm": True})
        empty = call("POST", "/dpp/studio/executions/export", {"directory": str(work)})
        ok("清空历史后导出 → history-empty",
           empty.get("ok") is False and empty.get("code") == "history-empty", empty)

        snap = call("GET", "/panel/snapshot?name=dppstudioreceiptexport")
        ok("dppstudioreceiptexport 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", ""))
           and os.path.getsize(snap.get("path", "")) > 1000, snap)
    finally:
        try:
            call("POST", "/dpp/studio/executions/clear", {"confirm": True})
        except Exception:
            pass
        try:
            if tab_index is not None:
                st = call("GET", "/state")
                for i in range(len(st.get("tabs") or []) - 1, -1, -1):
                    if (st["tabs"][i].get("url") or "").startswith(origin):
                        call("POST", "/close-tab", {"index": i})
        except Exception:
            pass
        server.shutdown()
        shutil.rmtree(work, ignore_errors=True)
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
