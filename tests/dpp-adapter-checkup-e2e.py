#!/usr/bin/env python3
"""DPP 选择器健康回归对比与审核包 E2E（v0.9.42 F-13）。

Fixture 页两次预览（DOM 改变前后）→ selector-health/diff（regressed/recovered/
newMissing 等）→ checkup/export 审核包 → verify 通过/篡改/缺文件/坏 JSON/forbidden
字段 → 不含页面文本/输入值/query/rect → 错误码/冲突 → 快照 dppadaptercheckup。
封闭实例，不联网、不占前台。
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
import urllib.parse

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok

STATE = {"v": 1}
PAGE_A = """<!doctype html><html><head><title>DPP Checkup Fixture</title></head><body>
<div id="page-text">PAGE-TEXT-SENTINEL-F13</div><input id="secret-input" value="INPUT-VALUE-SENTINEL-F13">
<div class="job-card"><h2 class="job-title">Alpha</h2></div>
<div class="dup">one</div><div class="dup">two</div>
<div class="hidden-card" style="display:none">hidden</div>
</body></html>"""
PAGE_B = """<!doctype html><html><head><title>DPP Checkup Fixture</title></head><body>
<div id="page-text">PAGE-TEXT-SENTINEL-F13-B</div><input id="secret-input" value="INPUT-VALUE-SENTINEL-F13-B">
<div class="job-title">Alpha only</div>
<div class="dup">only-one</div>
<div class="hidden-card">now-visible</div>
<div class="recovered-card">newly-visible</div>
</body></html>"""


class Fixture(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        body = (PAGE_A if STATE["v"] == 1 else PAGE_B).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def navigate(origin, v):
    STATE["v"] = v
    url = origin + f"/compose?token=URL-QUERY-SECRET-F13&v={v}"
    call("POST", "/navigate", {"url": url})
    deadline = time.time() + 15
    while time.time() < deadline:
        tabs = call("GET", "/state").get("tabs") or []
        for i, tab in enumerate(tabs):
            if tab.get("title") == "DPP Checkup Fixture":
                call("POST", "/switch-tab", {"index": i})
                ready = call("POST", "/execute", {
                    "index": i, "js": "document.readyState === 'complete'"}).get("result")
                if ready:
                    return True
        time.sleep(0.2)
    return False


def protocol():
    return {
        "protocolVersion": "desire/1", "profile": "ops",
        "views": {"list": {"item": ".job-card", "fields": {
            "title": ".job-title", "dup": ".dup", "hidden": ".hidden-card",
            "missing": ".does-not-exist", "recovered": ".recovered-card",
        }}},
    }


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = f"http://127.0.0.1:{server.server_port}"
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-f13-"))
    name = f"e2e-checkup-{int(time.time())}"
    try:
        proto = protocol()
        draft = call("POST", "/dpp/adapters/draft", {
            "name": name, "hosts": ["127.0.0.1"], "pathPrefixes": ["/compose"],
            "protocolBody": proto, "enabled": True})
        ok("F-13 setup: installed enabled draft adapter",
           draft.get("ok") is True, draft)
        ok("F-13 fixture A page loaded", navigate(origin, 1))
        prev_a = call("POST", "/dpp/studio/preview", {
            "protocol": proto, "name": name, "hosts": ["127.0.0.1"],
            "pathPrefixes": ["/compose"]})
        ok("F-13 preview A recorded did not error",
           prev_a.get("ok") is True, prev_a)
        ok("F-13 fixture B page loaded", navigate(origin, 2))
        prev_b = call("POST", "/dpp/studio/preview", {
            "protocol": proto, "name": name, "hosts": ["127.0.0.1"],
            "pathPrefixes": ["/compose"]})
        ok("F-13 preview B recorded did not error",
           prev_b.get("ok") is True, prev_b)
        health = call("GET", "/dpp/adapters/selector-health?name=" + urllib.parse.quote(name))
        entries = health.get("entries") or []
        ok("F-13 two fresh snapshots for adapter",
           health.get("ok") is True and len(entries) == 2
           and all(e.get("fresh") is True for e in entries), health)

        diff = call("GET", "/dpp/adapters/selector-health/diff?name=" + urllib.parse.quote(name))
        summary = diff.get("summary") or {}
        changes = diff.get("changes") or []
        ok("F-13 diff: ok and adapter/is",
           diff.get("ok") is True and diff.get("adapterName") == name
           and diff.get("baselineID") and diff.get("currentID")
           and diff.get("baselineID") != diff.get("currentID"), diff)
        ok("F-13 diff: regression/improved/new-missing counts",
           summary.get("regressed", 0) >= 1 and summary.get("newMissing", 0) >= 1
           and summary.get("recovered", 0) >= 1
           and summary.get("improved", 0) >= 1, summary)
        ok("F-13 diff: change rows carry direction/severity without raw page data",
           any(c.get("direction") == "regressed" and c.get("severity") == "error"
               for c in changes)
           and any(c.get("direction") == "improved" for c in changes), changes)
        blob = json.dumps({"diff": diff, "health": health})
        ok("F-13 bridge: no page text/input/query/rect sentinels",
           "PAGE-TEXT-SENTINEL" not in blob and "INPUT-VALUE-SENTINEL" not in blob
           and "URL-QUERY-SECRET" not in blob and '"rect"' not in blob, blob[:300])
        unknown = call("GET", "/dpp/adapters/selector-health/diff?name=no-such-adapter")
        ok("F-13 diff error: adapter-not-found",
           unknown.get("ok") is False and unknown.get("code") == "adapter-not-found", unknown)
        missing_id = call("GET", "/dpp/adapters/selector-health/diff?name="
                          + urllib.parse.quote(name)
                          + "&baseline=00000000-0000-4000-8000-000000000000")
        ok("F-13 diff error: snapshot-not-found",
           missing_id.get("ok") is False and missing_id.get("code") == "snapshot-not-found",
           missing_id)
        bad_name = call("GET", "/dpp/adapters/selector-health/diff?name=")
        ok("F-13 diff error: empty name invalid-input",
           bad_name.get("ok") is False and bad_name.get("code") == "invalid-input", bad_name)

        exported = call("POST", "/dpp/adapters/checkup/export", {
            "name": name, "directory": str(work)})
        ok("F-13 export: pack created with manifest/files metadata",
           exported.get("ok") is True and exported.get("adapterName") == name
           and exported.get("healthCount") == 2 and exported.get("hasDiff") is True
           and len(exported.get("files") or []) == 4, exported)
        folder = pathlib.Path(exported.get("folderPath") or "")
        ok("F-13 export: folder name/files present",
           folder.is_dir() and folder.name.startswith("DPPAdapterCheckup-")
           and all((folder / f).is_file() for f in
                   ("adapter.json", "checkup.json", "checkup.md", "manifest.json")),
           sorted(os.listdir(folder)) if folder.is_dir() else str(folder))
        pack_text = "\n".join((folder / f).read_text(errors="replace")
                              for f in ("adapter.json", "checkup.json", "checkup.md", "manifest.json"))
        ok("F-13 pack: no page text/input/query/rect/token sentinels",
           "PAGE-TEXT-SENTINEL" not in pack_text and "INPUT-VALUE-SENTINEL" not in pack_text
           and "URL-QUERY-SECRET" not in pack_text and '"rect"' not in pack_text
           and "token=" not in pack_text, pack_text[:300])
        ok("F-13 export: manifest digest consistent",
           (folder / "manifest.json").is_file()
           and json.loads((folder / "manifest.json").read_text()).get("schema")
               == "dpp-adapter-checkup-pack/1")

        verified = call("POST", "/dpp/adapters/checkup/verify", {"path": str(folder)})
        ok("F-13 verify: valid pack ok with no issues",
           verified.get("ok") is True and verified.get("adapterName") == name
           and verified.get("healthCount") == 2 and verified.get("hasDiff") is True
           and (verified.get("issues") or []) == [], verified)

        # Conflict: export into same directory with same second folder name.
        conflict = call("POST", "/dpp/adapters/checkup/export", {
            "name": name, "directory": str(work)})
        ok("F-13 export conflict: existing output folder output-exists",
           conflict.get("ok") is False and conflict.get("code") == "output-exists",
           conflict)

        # Tamper checkup.json (bytes/hash mismatch).
        tampered = work / "tampered"
        shutil.copytree(folder, tampered)
        with open(tampered / "checkup.json", "ab") as f:
            f.write(b" ")
        bad_verify = call("POST", "/dpp/adapters/checkup/verify", {"path": str(tampered)})
        ok("F-13 verify: tampered file rejected",
           bad_verify.get("ok") is False
           and any(i.get("code") in ("bytes-mismatch", "sha-mismatch")
                   for i in (bad_verify.get("issues") or [])), bad_verify)

        # Missing file.
        missing_dir = work / "missing"
        shutil.copytree(folder, missing_dir)
        (missing_dir / "checkup.md").unlink()
        missing_res = call("POST", "/dpp/adapters/checkup/verify", {"path": str(missing_dir)})
        ok("F-13 verify: missing file rejected",
           missing_res.get("ok") is False
           and any(i.get("code") == "missing-file" for i in (missing_res.get("issues") or [])),
           missing_res)

        # Bad JSON.
        bad_json = work / "badjson"
        shutil.copytree(folder, bad_json)
        (bad_json / "checkup.json").write_text("{broken")
        bad_json_res = call("POST", "/dpp/adapters/checkup/verify", {"path": str(bad_json)})
        ok("F-13 verify: invalid JSON rejected",
           bad_json_res.get("ok") is False, bad_json_res)

        # Forbidden field injected with manifest digest updated so the check reaches key scan.
        forbidden_dir = work / "forbidden"
        shutil.copytree(folder, forbidden_dir)
        checkup_obj = json.loads((forbidden_dir / "checkup.json").read_text())
        checkup_obj["pageText"] = "PAGE-TEXT-SENTINEL-F13"
        new_data = json.dumps(checkup_obj, sort_keys=True, separators=(",", ":")).encode()
        (forbidden_dir / "checkup.json").write_bytes(new_data)
        manifest_obj = json.loads((forbidden_dir / "manifest.json").read_text())
        for item in manifest_obj.get("files", []):
            if item.get("path") == "checkup.json":
                item["bytes"] = len(new_data)
                item["sha256"] = hashlib.sha256(new_data).hexdigest()
        (forbidden_dir / "manifest.json").write_text(
            json.dumps(manifest_obj, sort_keys=True, separators=(",", ":")))
        forbid_res = call("POST", "/dpp/adapters/checkup/verify", {"path": str(forbidden_dir)})
        ok("F-13 verify: forbidden field rejected",
           forbid_res.get("ok") is False
           and any(i.get("code") == "forbidden-field" for i in (forbid_res.get("issues") or [])),
           forbid_res)

        # Export errors.
        no_dir = call("POST", "/dpp/adapters/checkup/export", {"name": name})
        ok("F-13 export error: missing directory invalid-input",
           no_dir.get("ok") is False and no_dir.get("code") == "invalid-input", no_dir)
        bad_adapter = call("POST", "/dpp/adapters/checkup/export", {
            "name": "no-such-adapter-f13", "directory": str(work)})
        ok("F-13 export error: unknown adapter adapter-not-found",
           bad_adapter.get("ok") is False and bad_adapter.get("code") == "adapter-not-found",
           bad_adapter)
        bad_verify_path = call("POST", "/dpp/adapters/checkup/verify", {"path": str(work / "nope")})
        ok("F-13 verify error: missing directory missing-file issue",
           bad_verify_path.get("ok") is False
           and any(i.get("code") == "missing-file"
                   for i in (bad_verify_path.get("issues") or [])),
           bad_verify_path)

        snap, png = snapshot_ok("dppadaptercheckup")
        ok("F-13 snapshot dppadaptercheckup PNG", png, snap)
        return finish()
    finally:
        try:
            call("POST", "/dpp/adapters/remove", {"name": name})
        except Exception:
            pass
        server.shutdown()
        server.server_close()
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
