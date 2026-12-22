#!/usr/bin/env python3
"""v0.9.48 深水区定向 E2E（封闭实例，全自动）：
F-19 本地签名更新预检→确认→安装/钉住/篡改/撤销信任；
W-20 定时工作流真实到期执行→needs-review 阻断→恢复→工具排程；
V-20 工程 Look 含受管 LUT 导出→预览→重命名/替换导入→一步 undo；
I-19 批量水印部分失败→修复补跑→确认取消→预设持久化→Job 摘要快照；
O-19 公式引用/最后工作表保护；B-18 确认与撤销冲突零写；
P-20 真实草稿数据 ICS 导出→覆盖备份→行宽/转义/UID；
A-19 富草稿与完整排队记录跨进程重启恢复（结尾重启同一封闭 dataDir）。

用法：python3 tests/v0948-deep-e2e.py（run-targeted v0948-deep）
前置：封闭实例（run-targeted 起 / tools/launch-hermetic.sh）。不占前台。
"""
import base64
import datetime
import hashlib
import http.server
import json
import os
import pathlib
import re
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
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parents[1]
BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:420]}"), flush=True)


def call(method, path, body=None, timeout=90):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    except Exception as exc:
        return {"ok": False, "code": "request-failed", "error": str(exc)}
    try:
        return json.loads(raw) if raw else {}
    except Exception:
        return {"ok": False, "code": "non-json", "error": raw[:300]}


def sha_bytes(data):
    return hashlib.sha256(data).hexdigest()


def sha_file(path):
    return sha_bytes(pathlib.Path(path).read_bytes())


def file_state(path):
    p = pathlib.Path(path)
    return (sha_file(p), p.stat().st_mtime_ns)


def wait_until(producer, predicate, timeout=30, interval=0.15):
    end = time.time() + timeout
    last = None
    while time.time() < end:
        last = producer()
        if predicate(last):
            return last
        time.sleep(interval)
    return last


def bridge_alive():
    try:
        res = call("GET", "/state", timeout=3)
        return bool(res.get("startup"))
    except Exception:
        return False


def relaunch(data_dir):
    try:
        call("POST", "/app/quit", {}, timeout=10)
    except Exception:
        pass
    deadline = time.time() + 25
    while time.time() < deadline and bridge_alive():
        time.sleep(0.3)
    down = not bridge_alive()
    launched = False
    if down:
        proc = subprocess.run(
            ["bash", str(ROOT / "tools/launch-hermetic.sh"), data_dir],
            capture_output=True, text=True, timeout=90)
        launched = proc.returncode == 0
    deadline = time.time() + 45
    while time.time() < deadline and not bridge_alive():
        time.sleep(0.4)
    time.sleep(1.8)
    return down and launched and bridge_alive()


def flatten_bookmarks(nodes):
    out = []
    for node in nodes or []:
        if node.get("url"):
            out.append(node)
        out.extend(flatten_bookmarks(node.get("children")))
    return out


def job_row(job_id):
    rows = call("GET", "/jobs?limit=300").get("jobs") or []
    return next((r for r in rows if str(r.get("id", "")).lower() == str(job_id).lower()), None)


def wait_job(job_id, states=("done", "failed", "cancelled"), timeout=45):
    return wait_until(lambda: job_row(job_id),
                      lambda row: row is not None and row.get("state") in states,
                      timeout=timeout)


def read_json(path):
    return json.loads(pathlib.Path(path).read_text(encoding="utf-8"))


def sign_adapter(binary, source, dest, key=None):
    cmd = [str(binary), str(source), str(dest)] + ([key] if key else [])
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
    if proc.returncode != 0 or not pathlib.Path(dest).is_file():
        return None, proc.stderr[-300:]
    try:
        return json.loads(proc.stdout.strip().splitlines()[-1]), ""
    except Exception as exc:
        return None, f"{exc}: {proc.stdout[-200:]}"


def adapter_payload(name, version, host, note):
    return {
        "format": "desire/adapter-1",
        "name": name,
        "version": version,
        "hosts": [host],
        "pathPrefixes": ["/items/"],
        "protocolBody": {
            "protocolVersion": "desire/1",
            "views": {"list": {"item": ".card", "fields": {"title": ".t"}}},
        },
        "notes": note,
    }


def make_xlsx(path, sheets):
    """sheets: list of (name, cellXML). Build a minimal valid xlsx."""
    names = [name for name, _ in sheets]
    wb_sheets = "".join(
        f'<sheet name="{name}" sheetId="{i + 1}" r:id="rId{i + 1}"/>'
        for i, name in enumerate(names))
    workbook = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
                'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
                f'<sheets>{wb_sheets}</sheets></workbook>')
    rels = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            + "".join(
                f'<Relationship Id="rId{i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet{i + 1}.xml"/>'
                for i in range(len(sheets)))
            + '</Relationships>')
    overrides = "".join(
        f'<Override PartName="/xl/worksheets/sheet{i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        for i in range(len(sheets)))
    types = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
             '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
             '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
             f'{overrides}</Types>')

    def sheet_xml(cell):
        return ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
                f'<sheetData><row r="1">{cell}</row></sheetData></worksheet>')
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", types)
        z.writestr("_rels/.rels", '<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>')
        z.writestr("xl/workbook.xml", workbook)
        z.writestr("xl/_rels/workbook.xml.rels", rels)
        for i, (_, cell) in enumerate(sheets):
            z.writestr(f"xl/worksheets/sheet{i + 1}.xml", sheet_xml(cell))


PNG_1X1 = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")
CUBE_TEXT = (
    'TITLE "identity"\nLUT_3D_SIZE 2\n'
    "0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n")

WORKFLOW_PAGE = (
    "<!doctype html><html><head><meta charset=\"utf-8\"><title>W20</title></head>"
    "<body><input id=\"out\"><div id=\"marker\">ok</div></body></html>")


class WorkflowPageHandler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        body = WORKFLOW_PAGE.encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    initial = call("GET", "/state")
    startup = initial.get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    data_dir = startup["dataDir"]
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-v0948-deep-"))
    try:
        run_f19(work)
        run_w20()
        run_v20(work)
        run_i19(work)
        run_o19_b18(work)
        run_p20(work)
        run_a19(data_dir)
    finally:
        shutil.rmtree(work, ignore_errors=True)
    failed = [label for label, passed in checks if not passed]
    print(f"\nv0.9.48 deep E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


# ---------------------------------------------------------------- F-19

def run_f19(work):
    folder = work / "f19"
    folder.mkdir(parents=True, exist_ok=True)
    binary = work / "dpp-sign-adapter"
    compiled = subprocess.run(
        ["xcrun", "swiftc", str(ROOT / "tests/tools/dpp-sign-adapter.swift"),
         "-o", str(binary)],
        capture_output=True, text=True, timeout=120)
    ok("F-19 fixture signer compiled", compiled.returncode == 0 and binary.is_file(),
       compiled.stderr[-300:])
    if not (compiled.returncode == 0 and binary.is_file()):
        return
    tag = uuid.uuid4().hex[:8]
    name = f"f19-{tag}"
    host1, host2 = f"v1-{tag}.example", f"v2-{tag}.example"
    v1, v2, v0 = folder / "v1.json", folder / "v2.json", folder / "v0.json"
    v1.write_text(json.dumps(adapter_payload(name, 1, host1, "v1")), encoding="utf-8")
    v2.write_text(json.dumps(adapter_payload(name, 2, host2, "v2 changed")), encoding="utf-8")
    v0.write_text(json.dumps(adapter_payload(name, 0, host1, "v0")), encoding="utf-8")
    signed1, signed2, signed0 = folder / "v1-signed.json", folder / "v2-signed.json", folder / "v0-signed.json"
    meta1, err = sign_adapter(binary, v1, signed1)
    ok("F-19 signed v1 fixture", meta1 is not None, err)
    if not meta1:
        return
    fingerprint = meta1["fingerprint"]
    meta2, err = sign_adapter(binary, v2, signed2, meta1.get("privateKey"))
    meta0, err0 = sign_adapter(binary, v0, signed0, meta1.get("privateKey"))
    ok("F-19 signed v2/v0 with same publisher key",
       meta2 is not None and meta0 is not None
       and meta2.get("fingerprint") == fingerprint and meta0.get("fingerprint") == fingerprint,
       (err, err0))
    if not (meta2 and meta0):
        return
    trusted = False
    imported = False
    pinned = False
    try:
        res = call("POST", "/dpp/adapter-trust",
                   {"action": "trust", "fingerprint": fingerprint, "label": "F19 E2E"})
        trusted = any(k.get("fingerprint") == fingerprint for k in res.get("keys", []))
        ok("F-19 trust publisher key", trusted, res)
        imp = call("POST", "/dpp/adapters/import",
                   {"path": str(signed1), "confirmUpdate": True})
        imported = imp.get("ok") is True
        ok("F-19 import signed v1 local", imported, imp)
        if not imported:
            return
        source_url = f"https://local.fixture.invalid/{name}.json"
        pv = call("POST", "/diag/dpp/update/preview-local",
                  {"name": name, "path": str(signed2), "sourceURL": source_url})
        plan_id = pv.get("planID")
        raw_sha = pv.get("rawSHA256")
        ok("F-19 local signed preview → trusted diff plan",
           pv.get("ok") is True and bool(plan_id) and bool(raw_sha)
           and pv.get("signatureState") == "signed-trusted"
           and pv.get("pinState") == "none"
           and any(host2 in (a if isinstance(a, str) else json.dumps(a))
                   for a in ((pv.get("diff") or {}).get("hosts") or {}).get("added", [])),
           pv)
        if not (plan_id and raw_sha):
            return
        no_confirm = call("POST", "/dpp/adapters/update/apply",
                          {"planID": plan_id, "confirm": False, "expectedSHA256": raw_sha})
        ok("F-19 apply requires confirm", no_confirm.get("ok") is False
           and no_confirm.get("code") == "confirm-required", no_confirm)
        wrong_sha = call("POST", "/dpp/adapters/update/apply",
                         {"planID": plan_id, "confirm": True, "expectedSHA256": "0" * 64})
        ok("F-19 apply rejects changed expected SHA", wrong_sha.get("ok") is False
           and wrong_sha.get("code") == "pack-changed", wrong_sha)
        applied = call("POST", "/dpp/adapters/update/apply",
                       {"planID": plan_id, "confirm": True, "expectedSHA256": raw_sha})
        ok("F-19 apply installs previewed v2", applied.get("ok") is True
           and (applied.get("installed") or {}).get("version") == 2, applied)
        rows = call("GET", "/dpp/adapters").get("adapters") or []
        row = next((a for a in rows if a.get("name") == name), {})
        ok("F-19 installed adapter reflects v2 host/source",
           row.get("version") == 2 and host2 in (row.get("hosts") or [])
           and row.get("sourceURL") == source_url, row)
        hist = call("GET", "/dpp/adapters/history?name=" + urllib.parse.quote(name))
        hist_rows = None
        for key in ("history", "entries", "snapshots", "items"):
            if isinstance(hist.get(key), list):
                hist_rows = hist[key]
                break
        ok("F-19 update history backup written", bool(hist_rows), hist)
        call("POST", "/dpp/adapter-trust", {"action": "pin", "name": name, "version": 1})
        pinned = True
        downgrade = call("POST", "/diag/dpp/update/preview-local",
                         {"name": name, "path": str(signed0), "sourceURL": source_url})
        ok("F-19 pinned version rejects downgrade", downgrade.get("ok") is False
           and downgrade.get("code") == "version-pinned", downgrade)
        call("POST", "/dpp/adapter-trust", {"action": "unpin", "name": name})
        pinned = False
        envelope = read_json(signed2)
        envelope["payload"]["notes"] = "tampered after signing"
        tampered = folder / "tampered.json"
        tampered.write_text(json.dumps(envelope), encoding="utf-8")
        bad_sig = call("POST", "/diag/dpp/update/preview-local",
                       {"name": name, "path": str(tampered), "sourceURL": source_url})
        ok("F-19 tampered signature rejected", bad_sig.get("ok") is False
           and bad_sig.get("code") == "invalid-signature", bad_sig)
        call("POST", "/dpp/adapter-trust", {"action": "revoke", "fingerprint": fingerprint})
        trusted = False
        untrusted = call("POST", "/diag/dpp/update/preview-local",
                         {"name": name, "path": str(signed2), "sourceURL": source_url})
        ok("F-19 revoked key rejected as untrusted", untrusted.get("ok") is False
           and untrusted.get("code") == "untrusted-key", untrusted)
    finally:
        if pinned:
            call("POST", "/dpp/adapter-trust", {"action": "unpin", "name": name})
        if imported:
            call("POST", "/dpp/adapters/remove", {"name": name})
        if trusted:
            call("POST", "/dpp/adapter-trust", {"action": "revoke", "fingerprint": fingerprint})


# ---------------------------------------------------------------- W-20

def run_w20():
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), WorkflowPageHandler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{server.server_address[1]}"
    workflow_id = None
    workflow_name = None
    try:
        call("POST", "/navigate", {"url": base + "/main"})
        time.sleep(1.2)
        tpl = call("POST", "/workflow/template", {"template": "load-more", "url": base + "/main"})
        row = tpl.get("workflow") or {}
        workflow_id = row.get("id")
        workflow_name = row.get("name")
        ok("W-20 fixture workflow created", bool(workflow_id and workflow_name), tpl)
        if not workflow_id:
            return
        decl = [{"name": "city", "description": "City", "defaultValue": "Beijing",
                 "required": True, "type": "string"}]
        res = call("POST", "/workflow/edit", {"name": workflow_name, "op": "inputs", "inputs": decl})
        ok("W-20 declare required non-sensitive input", res.get("ok") is True, res)
        steps = [
            {"kind": "navigate", "url": base + "/main", "selectors": [], "sensitive": False},
            {"kind": "input", "selectors": ["#out"], "value": "{{city}}", "sensitive": False},
            {"kind": "assert", "selectors": ["#out"],
             "assertion": {"type": "value-equals", "expected": "{{city}}"},
             "sensitive": False},
        ]
        res = call("POST", "/workflow/edit", {"name": workflow_name, "op": "replace", "steps": steps})
        ok("W-20 fixture steps use input placeholder", res.get("ok") is True, res)
        sched = call("POST", "/workflow/schedule",
                     {"name": workflow_name, "everyMinutes": "5", "inputs": {"city": "Shanghai"}})
        ok("W-20 schedule with non-sensitive inputs", sched.get("ok") is True, sched)

        def schedule_row():
            rows = call("GET", "/workflow/schedules").get("schedules") or []
            return next((r for r in rows if r.get("workflowID") == workflow_id), None)

        sr = wait_until(schedule_row, lambda r: r is not None, timeout=10)
        ok("W-20 schedule row exposes inputs and ready=true",
           sr is not None and (sr.get("inputs") or {}).get("city") == "Shanghai"
           and sr.get("ready") is True and not sr.get("reason"), sr)

        now = datetime.datetime.now(datetime.timezone.utc)
        iso1 = (now + datetime.timedelta(minutes=10)).strftime("%Y-%m-%dT%H:%M:%SZ")
        ev1 = call("POST", "/agent/tasks/evaluate", {"now": iso1})
        ok("W-20 due workflow fired", ev1.get("ok") is True
           and workflow_name in (ev1.get("fired") or []), ev1)

        def runs():
            return call("GET", "/workflow/runs?name=" + urllib.parse.quote(workflow_name)).get("runs") or []

        r1 = wait_until(runs, lambda rows: any(r.get("trigger") == "scheduled" for r in rows),
                        timeout=30)
        sched_run = next((r for r in r1 if r.get("trigger") == "scheduled"), {})
        ok("W-20 scheduled workflow run succeeded with all steps",
           sched_run.get("ok") is True and len(sched_run.get("steps") or []) == 3, sched_run)
        ok("W-20 scheduled run history does not leak input value",
           "Shanghai" not in json.dumps(r1, ensure_ascii=False), r1[:1])
        sr = wait_until(schedule_row,
                        lambda r: r is not None and "workflow ok" in str(r.get("lastResult") or ""),
                        timeout=20)
        ok("W-20 schedule lastResult records success",
           sr is not None and "workflow ok" in str(sr.get("lastResult") or ""), sr)

        # Change declaration → needs-review preflight blocks execution.
        decl_changed = [{"name": "city", "description": "City changed", "defaultValue": "Beijing",
                         "required": False, "type": "string"}]
        edit2 = call("POST", "/workflow/edit",
                     {"name": workflow_name, "op": "inputs", "inputs": decl_changed})
        ok("W-20 change input declaration", edit2.get("ok") is True, edit2)
        sr = wait_until(schedule_row,
                        lambda r: r is not None and r.get("ready") is False
                        and r.get("reason") == "needs-review", timeout=10)
        ok("W-20 changed inputs mark schedule needs-review",
           sr is not None and sr.get("ready") is False and sr.get("reason") == "needs-review", sr)
        before_runs = {r.get("id") for r in runs()}
        iso2 = (now + datetime.timedelta(minutes=20)).strftime("%Y-%m-%dT%H:%M:%SZ")
        ev2 = call("POST", "/agent/tasks/evaluate", {"now": iso2})
        ok("W-20 needs-review task fired check", ev2.get("ok") is True
           and workflow_name in (ev2.get("fired") or []), ev2)
        sr = wait_until(schedule_row,
                        lambda r: r is not None and "needs-review" in str(r.get("lastResult") or ""),
                        timeout=20)
        ok("W-20 needs-review blocks workflow execution",
           sr is not None and "failed" in str(sr.get("lastResult") or "")
           and "needs-review" in str(sr.get("lastResult") or "")
           and {r.get("id") for r in runs()} == before_runs, sr)
        task_runs = call("GET", "/agent/tasks/runs?name=" + urllib.parse.quote(workflow_name) +
                         "&limit=5").get("runs") or []
        ok("W-20 blocked task run recorded failure",
           any(r.get("status") == "failed" and "needs-review" in str(r.get("error") or "")
               for r in task_runs), task_runs[:2])

        # Restore declaration → ready again → scheduled run succeeds.
        restore = call("POST", "/workflow/edit",
                       {"name": workflow_name, "op": "inputs", "inputs": decl})
        ok("W-20 restore input declaration", restore.get("ok") is True, restore)
        sr = wait_until(schedule_row, lambda r: r is not None and r.get("ready") is True, timeout=10)
        ok("W-20 restored inputs ready again", sr is not None and sr.get("ready") is True, sr)
        iso3 = (now + datetime.timedelta(minutes=30)).strftime("%Y-%m-%dT%H:%M:%SZ")
        ev3 = call("POST", "/agent/tasks/evaluate", {"now": iso3})
        ok("W-20 restored workflow fired", ev3.get("ok") is True
           and workflow_name in (ev3.get("fired") or []), ev3)
        runs3 = wait_until(runs, lambda rows: any(
            r.get("id") not in before_runs and r.get("trigger") == "scheduled" and r.get("ok") is True
            for r in rows), timeout=30)
        ok("W-20 restored workflow succeeds again", any(
            r.get("id") not in before_runs and r.get("trigger") == "scheduled" and r.get("ok") is True
            for r in runs3), runs3[:2])

        # Existing scheduleWorkflow tool accepts inputs and updates same schedule.
        chain = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "scheduleWorkflow",
            "args": {"workflow": workflow_name, "everyMinutes": "5",
                     "inputs": {"city": "ToolCity"}}}]})
        ok("W-20 scheduleWorkflow tool accepts inputs",
           chain.get("ok") is True and "Scheduled" in str(chain.get("text") or ""), chain)
        sr = wait_until(schedule_row,
                        lambda r: r is not None and (r.get("inputs") or {}).get("city") == "ToolCity",
                        timeout=10)
        ok("W-20 tool-scheduled inputs persisted",
           sr is not None and (sr.get("inputs") or {}).get("city") == "ToolCity", sr)
    finally:
        if workflow_name:
            call("POST", "/workflow/unschedule", {"name": workflow_name})
        if workflow_id:
            call("POST", "/workflow/delete", {"id": workflow_id})
        if workflow_name:
            call("POST", "/workflow/runs/clear", {"name": workflow_name})
        server.shutdown()
        server.server_close()


# ---------------------------------------------------------------- V-20

def run_v20(work):
    folder = work / "v20"
    folder.mkdir(parents=True, exist_ok=True)
    cube = folder / "identity.cube"
    cube.write_text(CUBE_TEXT, encoding="utf-8")
    call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
    ready = False
    deadline = time.time() + 25
    while time.time() < deadline:
        if call("POST", "/video/edit", {"action": "state"}).get("ok") is True:
            ready = True
            break
        time.sleep(0.3)
    ok("V-20 open VideoPro editor", ready)
    if not ready:
        return
    try:
        def vedit(body):
            return call("POST", "/video/edit", body)

        vedit({"action": "new"})
        added = vedit({"action": "addtext", "text": "Pack A", "at": 0, "duration": 2})
        st = vedit({"action": "state"})
        clips = st.get("clips") or []
        ok("V-20 fixture clip created", added.get("ok") is True and len(clips) >= 1, st)
        if not clips:
            return
        clip = clips[0].get("id")
        graded = vedit({"action": "color", "op": "set", "id": clip, "exposure": 0.6})
        lut = vedit({"action": "color", "op": "lut", "id": clip, "path": str(cube)})
        ok("V-20 clip grade + managed LUT", graded.get("ok") is True and lut.get("ok") is True,
           (graded, lut))
        saved = vedit({"action": "colorlook", "op": "save", "name": "Pack Warm", "clip": clip})
        ok("V-20 save Look", saved.get("ok") is True, saved)

        exported = call("POST", "/video/color-look-pack/export", {"parent": str(folder)})
        pack = pathlib.Path(exported.get("path") or "")
        ok("V-20 export pack with hash/lut count",
           exported.get("ok") is True and pack.is_dir() and exported.get("lookCount") == 1
           and exported.get("lutCount") == 1 and len(str(exported.get("packHash") or "")) == 64,
           exported)
        if not pack.is_dir():
            return
        manifest = read_json(pack / "manifest.json")
        looks_pack = read_json(pack / "looks.json")
        lut_files = list((pack / "luts").glob("*.cube"))
        ok("V-20 pack files + content-addressed LUT",
           manifest.get("schema") == "desire-video-color-look/1"
           and len(looks_pack) == 1 and len(lut_files) == 1
           and lut_files[0].name == manifest["luts"][0]["sha256"] + ".cube"
           and sha_file(lut_files[0]) == manifest["luts"][0]["sha256"]
           and export_pack_consistent(manifest),
           {"manifest": manifest, "files": [p.name for p in lut_files]})

        preview = call("POST", "/video/color-look-pack/preview", {"packURL": str(pack)})
        ok("V-20 bridge preview is read-only and reports Look/LUT",
           preview.get("ok") is True and preview.get("lookCount") == 1
           and preview.get("lutCount") == 1
           and (preview.get("looks") or [{}])[0].get("name") == "Pack Warm"
           and preview.get("packHash") == manifest.get("packHash"), preview)
        pack_hash = preview.get("packHash") or manifest.get("packHash")

        # Second project with a conflicting Look name.
        vedit({"action": "new"})
        vedit({"action": "addtext", "text": "Pack B", "at": 0, "duration": 2})
        st2 = vedit({"action": "state"})
        clip2 = (st2.get("clips") or [{}])[0].get("id")
        vedit({"action": "color", "op": "set", "id": clip2, "exposure": 0.2})
        vedit({"action": "colorlook", "op": "save", "name": "Pack Warm", "clip": clip2})
        applied = call("POST", "/video/color-look-pack/apply",
                       {"packURL": str(pack), "expectedPackHash": pack_hash,
                        "policy": "rename"})
        listed = vedit({"action": "colorlook", "op": "list"})
        names = [l.get("name") for l in listed.get("looks") or []]
        imported = next((l for l in listed.get("looks") or []
                         if l.get("name") == "Pack Warm (2)"), {})
        lut_path = pathlib.Path(str(imported.get("lutPath") or ""))
        ok("V-20 rename policy imports as Pack Warm (2) with managed LUT",
           applied.get("ok") is True and applied.get("applied") == 1
           and applied.get("lookCount") == 2
           and "Pack Warm" in names and "Pack Warm (2)" in names
           and lut_path.is_file() and lut_path.name.endswith(".cube")
           and "lookpack" in lut_path.name,
           (applied, listed, str(lut_path)))
        ok("V-20 imported LUT bytes match pack content",
           lut_path.is_file() and sha_file(lut_path) == sha_file(lut_files[0]),
           (str(lut_path), lut_files[0]))

        undone = vedit({"action": "undo"})
        after_undo = vedit({"action": "colorlook", "op": "list"})
        names_after = [l.get("name") for l in after_undo.get("looks") or []]
        ok("V-20 one undo removes imported Look",
           undone.get("ok") is True and names_after == ["Pack Warm"], (undone, after_undo))

        no_confirm = call("POST", "/video/color-look-pack/apply",
                          {"packURL": str(pack), "expectedPackHash": pack_hash,
                           "policy": "replace", "confirmReplace": False})
        ok("V-20 replace requires confirmReplace",
           no_confirm.get("ok") is False and no_confirm.get("code") == "confirm-required",
           no_confirm)
        replaced = call("POST", "/video/color-look-pack/apply",
                        {"packURL": str(pack), "expectedPackHash": pack_hash,
                         "policy": "replace", "confirmReplace": True})
        after_replace = vedit({"action": "colorlook", "op": "list"})
        rows = after_replace.get("looks") or []
        ok("V-20 replace updates existing Look in place",
           replaced.get("ok") is True and replaced.get("applied") == 1
           and len(rows) == 1 and rows[0].get("name") == "Pack Warm"
           and bool(rows[0].get("lutPath")) and pathlib.Path(rows[0]["lutPath"]).is_file(),
           (replaced, after_replace))
        stale = call("POST", "/video/color-look-pack/apply",
                     {"packURL": str(pack), "expectedPackHash": "0" * 64, "policy": "skip"})
        ok("V-20 changed pack hash rejected",
           stale.get("ok") is False and stale.get("code") == "pack-changed", stale)
        bad_path = call("POST", "/video/color-look-pack/preview",
                        {"packURL": str(folder / "missing-pack")})
        ok("V-20 missing pack rejected", bad_path.get("ok") is False
           and bad_path.get("code") == "invalid-package", bad_path)
    finally:
        call("POST", "/video/edit", {"action": "new"})


def export_pack_consistent(manifest):
    # looksSHA256 is verified by preview endpoint; here check manifest hash shape.
    return isinstance(manifest.get("looksSHA256"), str) and len(manifest["looksSHA256"]) == 64


# ---------------------------------------------------------------- I-19

def run_i19(work):
    # Partial failure, retry failed, no-failed, preset persistence, snapshot.
    folder = work / "i19_partial"
    folder.mkdir(parents=True, exist_ok=True)
    good = folder / "good.png"
    bad = folder / "bad.png"
    good.write_bytes(PNG_1X1)
    bad.write_bytes(b"not a png at all")
    source_good = file_state(good)
    started = call("POST", "/image/batch-watermark/start",
                   {"folder": str(folder),
                    "watermark": {"kind": "text", "text": "I19", "opacity": 0.5}})
    ok("I-19 start partial-failure batch", started.get("ok") is True and started.get("jobID"), started)
    if not started.get("jobID"):
        return
    job1 = started["jobID"]
    wait_job(job1)
    manifest = wait_until(lambda: call("GET", "/image/batch-watermark/manifest?jobID=" + job1),
                          lambda m: m.get("ok") is True, timeout=15)
    items = {i.get("sourceRelativePath"): i for i in manifest.get("items") or []}
    ok("I-19 bad image recorded failed, good done",
       manifest.get("summary", {}).get("done") == 1
       and manifest.get("summary", {}).get("failed") == 1
       and items.get("good.png", {}).get("state") == "done"
       and items.get("bad.png", {}).get("state") == "failed"
       and items.get("bad.png", {}).get("errorCode") == "load-failed", manifest)
    out_dir = folder / "Watermarked"
    good_out = out_dir / "good.png"
    ok("I-19 failed item has no output; source unchanged",
       good_out.is_file() and not (out_dir / "bad.png").exists()
       and file_state(good) == source_good, list(out_dir.glob("*")))
    good_out_state = file_state(good_out)

    bad.write_bytes(PNG_1X1)
    retry = call("POST", "/image/batch-watermark/retry", {"jobID": job1})
    ok("I-19 retry creates new job for only failed item",
       retry.get("ok") is True and retry.get("retried") == 1
       and retry.get("jobID") and retry.get("jobID") != job1, retry)
    if not retry.get("jobID"):
        return
    job2 = retry["jobID"]
    wait_job(job2)
    manifest2 = wait_until(lambda: call("GET", "/image/batch-watermark/manifest?jobID=" + job1),
                           lambda m: m.get("ok") is True
                           and m.get("summary", {}).get("failed") == 0
                           and m.get("summary", {}).get("done") == 2, timeout=15)
    items2 = {i.get("sourceRelativePath"): i for i in manifest2.get("items") or []}
    ok("I-19 retry updates manifest: all done, attempts 1/2, done output untouched",
       manifest2.get("summary", {}).get("done") == 2
       and items2.get("good.png", {}).get("attempts") == 1
       and items2.get("bad.png", {}).get("attempts") == 2
       and file_state(good_out) == good_out_state
       and (out_dir / "bad.png").is_file()
       and (out_dir / "manifest.json.bak").is_file(), manifest2)
    again = call("POST", "/image/batch-watermark/retry", {"jobID": job1})
    ok("I-19 retry with no failed items rejected",
       again.get("ok") is False and again.get("code") == "no-failed-items", again)

    # Preset save (persistence checked after the A-19 restart later).
    preset_name = "E2E Watermark " + uuid.uuid4().hex[:4]
    saved = call("POST", "/diag/image-batch-watermark/preset",
                 {"action": "save", "name": preset_name,
                  "params": {"kind": "text", "text": "PRESET", "opacity": 0.4}})
    ok("I-19 save local watermark preset",
       saved.get("ok") is True
       and any(p.get("name") == preset_name for p in saved.get("presets") or []), saved)

    # Snapshot fixture for JobDetail summary.
    snap = call("GET", "/panel/snapshot?name=imagebatchwatermarkdetail", timeout=60)
    snap_path = pathlib.Path(str(snap.get("path") or ""))
    ok("I-19 imagebatchwatermarkdetail snapshot",
       snap_path.is_file() and snap_path.stat().st_size > 1000
       and snap.get("width", 0) >= 420 and snap.get("height", 0) >= 110
       and snap.get("done") == 4 and snap.get("total") == 6
       and snap.get("failed") == 1 and snap.get("cancelled") == 1, snap)

    # Deterministic cancel: hold after first item, then /jobs/cancel.
    cancel_dir = work / "i19_cancel"
    cancel_dir.mkdir(parents=True, exist_ok=True)
    hashes = {}
    for idx in range(3):
        p = cancel_dir / f"img{idx}.png"
        p.write_bytes(PNG_1X1)
        hashes[p.name] = file_state(p)
    call("POST", "/diag/image-batch-watermark/hold", {"next": True})
    try:
        cstarted = call("POST", "/image/batch-watermark/start",
                        {"folder": str(cancel_dir),
                         "watermark": {"kind": "text", "text": "STOP", "opacity": 0.5}})
        cid = cstarted.get("jobID")
        ok("I-19 cancel fixture started", cstarted.get("ok") is True and bool(cid), cstarted)
        if not cid:
            return
        cm = wait_until(lambda: call("GET", "/image/batch-watermark/manifest?jobID=" + cid),
                        lambda m: m.get("ok") is True and m.get("summary", {}).get("done", 0) >= 1,
                        timeout=15)
        ok("I-19 hold after first item", cm.get("summary", {}).get("done") == 1, cm)
        row_running = job_row(cid)
        canceled = call("POST", "/jobs/cancel", {"id": cid})
        ok("I-19 JobControl cancel accepted",
           row_running is not None and row_running.get("state") == "running"
           and canceled.get("ok") is True, (row_running, canceled))
        wait_job(cid, states=("cancelled",), timeout=20)
        row = job_row(cid)
        cm2 = wait_until(lambda: call("GET", "/image/batch-watermark/manifest?jobID=" + cid),
                         lambda m: m.get("ok") is True
                         and m.get("summary", {}).get("cancelled") == 2, timeout=15)
        cout = cancel_dir / "Watermarked"
        files = sorted(p.name for p in cout.glob("*.png")) if cout.is_dir() else []
        ok("I-19 cancel keeps done item, marks rest cancelled, sources untouched",
           row is not None and row.get("state") == "cancelled"
           and cm2.get("summary", {}).get("done") == 1
           and cm2.get("summary", {}).get("cancelled") == 2
           and cm2.get("summary", {}).get("pending") == 0
           and files == ["img0.png"]
           and all(file_state(cancel_dir / name) == st for name, st in hashes.items()),
           (row, cm2, files))
    finally:
        call("POST", "/diag/image-batch-watermark/hold", {"clear": True})


# ---------------------------------------------------------------- O-19 / B-18

def run_o19_b18(work):
    book = work / "formula.xlsx"
    alpha = '<c r="A1" t="inlineStr"><is><t>Alpha</t></is></c>'
    beta_formula = '<c r="A1"><f>Alpha!A1</f><v>1</v></c>'
    make_xlsx(book, [("Alpha", alpha), ("Beta", beta_formula)])
    before = sha_file(book)
    res = call("POST", "/documents/spreadsheet/sheet-op",
               {"path": str(book), "op": "rename", "sheet": 1, "name": "Renamed"})
    ok("O-19 formula reference rename refused and file unchanged",
       res.get("ok") is False and res.get("code") == "formula-reference"
       and sha_file(book) == before, res)
    single = work / "single.xlsx"
    make_xlsx(single, [("Only", alpha)])
    single_before = sha_file(single)
    res = call("POST", "/documents/spreadsheet/sheet-op",
               {"path": str(single), "op": "delete", "sheet": 1, "confirm": True})
    ok("O-19 last sheet delete refused and file unchanged",
       res.get("ok") is False and res.get("code") == "last-sheet"
       and sha_file(single) == single_before, res)

    # B-18 confirm gate and undo conflict zero-write.
    tag = uuid.uuid4().hex[:8]
    old_url = f"https://old-{tag}.example/a"
    new_url = f"https://new-{tag}.example/a"
    manual_url = f"https://manual-{tag}.example/a"
    call("POST", "/bookmarks/add", {"title": "B18 Deep", "url": old_url})
    rows = flatten_bookmarks(call("GET", "/bookmarks?tree=1").get("tree", []))
    bid = next((r.get("id") for r in rows if r.get("url") == old_url), None)
    ok("B-18 fixture bookmark added", bool(bid), rows[-3:])
    if not bid:
        return
    try:
        entries = [{"id": bid, "title": "B18 Deep", "oldURL": old_url, "destination": new_url}]
        pv = call("POST", "/bookmarks/redirects/preview", {"entries": entries})
        plan_id = pv.get("planID")
        ok("B-18 deep preview", pv.get("ok") is True and bool(plan_id), pv)
        if plan_id:
            no = call("POST", "/bookmarks/redirects/apply",
                      {"entries": entries, "bookmarkIDs": [bid], "planHash": plan_id, "confirm": False})
            ok("B-18 apply requires confirm",
               no.get("ok") is False and no.get("code") == "confirm-required", no)
            rows2 = flatten_bookmarks(call("GET", "/bookmarks?tree=1").get("tree", []))
            ok("B-18 unconfirmed apply zero-write",
               any(r.get("id") == bid and r.get("url") == old_url for r in rows2))
            ap = call("POST", "/bookmarks/redirects/apply",
                      {"entries": entries, "bookmarkIDs": [bid], "planHash": plan_id, "confirm": True})
            ok("B-18 apply updates URL", ap.get("ok") is True and ap.get("updated") == 1, ap)
            call("POST", "/bookmarks/update", {"id": bid, "url": manual_url})
            undo = call("POST", "/bookmarks/redirects/undo", {"confirm": True})
            rows3 = flatten_bookmarks(call("GET", "/bookmarks?tree=1").get("tree", []))
            ok("B-18 undo conflict returns conflict and zero-writes",
               undo.get("ok") is False and undo.get("code") == "undo-conflict"
               and bid in (undo.get("ids") or [])
               and any(r.get("id") == bid and r.get("url") == manual_url for r in rows3), undo)
    finally:
        call("POST", "/bookmarks/remove", {"id": bid})


# ---------------------------------------------------------------- P-20

def run_p20(work):
    today = datetime.date.today()
    day = today + datetime.timedelta(days=3)
    tag = uuid.uuid4().hex[:6]
    title1 = f"P20, 标题; 分号 {tag}"
    title2 = f"P20 第二条 {tag}"
    created = []
    try:
        p1 = call("POST", "/promotion/post", {
            "platform": "X", "title": title1,
            "body": "ICS export test body, no publish.", "status": "draft",
            "plannedFor": day.isoformat()})
        p2 = call("POST", "/promotion/post", {
            "platform": "V2EX", "title": title2,
            "body": "Second draft", "status": "draft",
            "plannedFor": (day + datetime.timedelta(days=1)).isoformat()})
        for r in (p1, p2):
            pid = (r.get("post") or {}).get("id") or r.get("id")
            if pid:
                created.append(pid)
        ok("P-20 fixture drafts created", len(created) == 2, (p1, p2))
        if len(created) < 2:
            return
        prev = call("GET", "/promotion/calendar/ics/preview?drafts=1&published=0&campaigns=0&runbook=0")
        ok("P-20 preview counts real drafts",
           prev.get("ok") is True and prev.get("drafts", 0) >= 2
           and prev.get("total") == prev.get("drafts") and not prev.get("truncated"), prev)
        out = work / "calendar.ics"
        ex = call("POST", "/promotion/calendar/ics/export", {
            "path": str(out), "drafts": True, "published": False,
            "campaigns": False, "runbook": False, "overwrite": False})
        ok("P-20 export populated calendar",
           ex.get("ok") is True and out.is_file() and ex.get("events") == prev.get("total")
           and ex.get("bytes") == out.stat().st_size
           and ex.get("sha256") == sha_file(out), ex)
        raw = out.read_bytes()
        text = raw.decode("utf-8")
        lines = text.split("\r\n")
        expected_summary1 = "SUMMARY:" + title1.replace(",", "\\,").replace(";", "\\;")
        ok("P-20 CRLF/VCALENDAR/UID/value rules",
           text.startswith("BEGIN:VCALENDAR\r\n") and text.endswith("END:VCALENDAR\r\n")
           and text.count("BEGIN:VEVENT") == prev.get("total")
           and expected_summary1 in text
           and "DTSTART;VALUE=DATE:" in text
           and "SUMMARY:P20\\, 标题\\; 分号" in text
           and f"UID:post-{created[0]}@desire.local" in text,
           {"first": lines[:12], "events": text.count("BEGIN:VEVENT")})
        ok("P-20 every physical line <=75 UTF-8 bytes",
           all(len(line.encode("utf-8")) <= 75 for line in lines if line), max(
               (len(line.encode("utf-8")) for line in lines), default=0))
        no_over = call("POST", "/promotion/calendar/ics/export", {
            "path": str(out), "drafts": True, "published": False,
            "campaigns": False, "runbook": False, "overwrite": False})
        ok("P-20 existing output refused without overwrite",
           no_over.get("ok") is False and no_over.get("code") == "output-exists", no_over)
        over = call("POST", "/promotion/calendar/ics/export", {
            "path": str(out), "drafts": True, "published": False,
            "campaigns": False, "runbook": False, "overwrite": True})
        bak = pathlib.Path(str(out) + ".bak")
        ok("P-20 overwrite keeps identical .bak and verifies",
           over.get("ok") is True and bak.is_file()
           and bak.read_bytes() == raw and out.read_bytes() == raw, (over, bak.exists()))
        bad_ext = call("POST", "/promotion/calendar/ics/export", {
            "path": str(work / "calendar.txt"), "drafts": True})
        ok("P-20 non-ics path rejected",
           bad_ext.get("ok") is False and bad_ext.get("code") == "invalid-path", bad_ext)
    finally:
        for pid in created:
            try:
                call("POST", "/promotion/post/remove", {"id": pid})
            except Exception:
                pass


# ---------------------------------------------------------------- A-19 (restart last)

def run_a19(data_dir):
    preset_rows = call("POST", "/diag/image-batch-watermark/preset", {"action": "list"}).get("presets") or []
    ok("I-19 preset visible before restart", len(preset_rows) >= 1, preset_rows)

    tag = uuid.uuid4().hex[:8]
    now_epoch = int(time.time())
    fixture = {
        "format": "desire-conversation/1", "exportedAt": now_epoch,
        "title": f"v0948 deep draft {tag}", "model": "fake",
        "messages": [{"id": str(uuid.uuid4()), "role": "user",
                      "content": "hello deep", "createdAt": now_epoch}],
    }
    imported = call("POST", "/agent/conversations/import",
                    {"json": json.dumps(fixture, ensure_ascii=False)})
    cid = imported.get("id")
    ok("A-19 import live conversation", bool(cid), imported)
    if not cid:
        return
    try:
        state0 = call("POST", "/diag/agent-draft", {"action": "state"})
        ok("A-19 imported conversation is live",
           state0.get("conversationID") == cid, state0)
        set_rich = call("POST", "/diag/agent-draft",
                        {"action": "set", "text": "草稿跨重启 v0948", "rich": True})
        seeded = call("POST", "/diag/agent-draft", {"action": "seedQueue"})
        ok("A-19 rich draft + full queue seeded in live conversation",
           set_rich.get("ok") is True and seeded.get("ok") is True
           and seeded.get("draft") == "草稿跨重启 v0948"
           and seeded.get("draftImageCount") == 1
           and seeded.get("draftAttachmentCount") == 1
           and seeded.get("draftQuote") == "quoted excerpt v0948"
           and seeded.get("queuedCount") == 2, seeded)
        rows = seeded.get("queued") or []
        ok("A-19 queued fixture fields complete",
           len(rows) == 2
           and rows[0].get("origin") == "user" and rows[0].get("imageCount") == 1
           and rows[0].get("attachmentNames") == ["queued-note.txt"]
           and rows[0].get("hasQuote") is True
           and rows[0].get("quote") == "queued quoted excerpt v0948"
           and rows[1].get("origin") == "system" and rows[1].get("text") == "queued system v0948",
           rows)
        exported = call("GET", "/agent/conversations/json")
        dumped = json.dumps(exported, ensure_ascii=False)
        ok("A-19 draft and queued records stay out of conversation export",
           "草稿跨重启 v0948" not in dumped and "queued rich v0948" not in dumped
           and "queued system v0948" not in dumped, dumped[:400])
        time.sleep(1.4)  # DiskStore debounce
        ok("A-19 relaunch same hermetic dataDir", relaunch(data_dir))
        st_after = call("POST", "/diag/agent-draft", {"action": "state"})
        auto_restored = (st_after.get("conversationID") == cid
                         and st_after.get("draft") == "草稿跨重启 v0948")
        if not auto_restored:
            opened = call("POST", "/agent/open", {"conversationId": cid})
            time.sleep(0.6)
            st_after = call("POST", "/diag/agent-draft", {"action": "state"})
            ok("A-19 reopen saved conversation after restart", opened.get("ok") is True, opened)
        else:
            ok("A-19 latest conversation auto-restored after restart", True)
        ok("A-19 draft rich fields survive process restart",
           st_after.get("draft") == "草稿跨重启 v0948"
           and st_after.get("draftImageCount") == 1
           and st_after.get("draftAttachmentCount") == 1
           and st_after.get("draftQuote") == "quoted excerpt v0948", st_after)
        qrows = st_after.get("queued") or []
        ok("A-19 queued full records (ids/images/attachments/quote/origin) survive restart",
           st_after.get("queuedCount") == 2 and len(qrows) == 2
           and qrows[0].get("id") == rows[0].get("id")
           and qrows[0].get("origin") == "user" and qrows[0].get("imageCount") == 1
           and qrows[0].get("attachmentNames") == ["queued-note.txt"]
           and qrows[0].get("quote") == "queued quoted excerpt v0948"
           and qrows[1].get("origin") == "system"
           and qrows[1].get("text") == "queued system v0948", (st_after, qrows))
        presets_after = call("POST", "/diag/image-batch-watermark/preset",
                             {"action": "list"}).get("presets") or []
        ok("I-19 watermark preset persisted across restart",
           any(p.get("name", "").startswith("E2E Watermark ") for p in presets_after),
           presets_after)
        for p in presets_after:
            if str(p.get("name", "")).startswith("E2E Watermark "):
                call("POST", "/diag/image-batch-watermark/preset",
                     {"action": "remove", "id": p.get("id")})
    finally:
        try:
            call("POST", "/diag/agent-draft", {"action": "reset"})
            call("POST", "/conversations/delete", {"id": cid})
        except Exception:
            pass


if __name__ == "__main__":
    sys.exit(main())
