#!/usr/bin/env python3
"""v0.9.50 八项定向 E2E（封闭实例 + 桥；不占前台/不联网真实服务）。

用法：python3 tests/v0950-e2e.py --only <area>
areas: cli-skill / promotion-reminder-slots / schedule-timezone-batch /
       video-colorlook-library / image-preset-pack-v2 / xlsx-sheet-formula-rename /
       approval-change-preview / page-snapshot-scope
"""
import datetime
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
import urllib.request
import uuid
import zipfile
import struct
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import dev_bundle, guard_single_dev_instance, instance_data_dir  # noqa: E402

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
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
        try:
            return json.loads(raw) if raw else {}
        except Exception:
            return {"ok": False, "error": raw[:300]}
    except Exception as exc:
        return {"ok": False, "error": str(exc)}


def wait_until(fn, pred, timeout=20, interval=0.25):
    end = time.time() + timeout
    value = None
    while time.time() < end:
        value = fn()
        if pred(value):
            return value
        time.sleep(interval)
    return value


def run_cli(cli, data_dir, args, timeout=20):
    proc = subprocess.run([str(cli), "--data-dir", str(data_dir)] + list(args),
                          capture_output=True, text=True, timeout=timeout)
    parsed = None
    if "--json" in args:
        text = (proc.stdout.strip() or proc.stderr.strip())
        try:
            parsed = json.loads(text.splitlines()[-1]) if text else None
        except Exception:
            parsed = None
    return proc.returncode, parsed, proc.stdout, proc.stderr


def area_cli_skill():
    bundle = dev_bundle()
    cli = pathlib.Path(bundle) / "Contents/Helpers/desire"
    guide = pathlib.Path(bundle) / "Contents/Resources/CLI/desire-skill.md"
    data_dir = pathlib.Path(tempfile.mkdtemp(prefix="v0950-cli-"))
    try:
        ok("B-23 bundled guide present", guide.is_file() and len(guide.read_bytes()) > 100, str(guide))
        if not cli.is_file() or not guide.is_file():
            return
        code, parsed, out, err = run_cli(cli, data_dir, ["skill"])
        ok("B-23 skill raw bytes match bundle", code == 0 and out.encode("utf-8") == guide.read_bytes(), out[:120] + err[:120])
        code, parsed, out, err = run_cli(cli, data_dir, ["skill", "--json"])
        expected_sha = __import__("hashlib").sha256(guide.read_bytes()).hexdigest()
        ok("B-23 skill --json fields", code == 0 and parsed and parsed.get("ok") is True
           and parsed.get("schemaVersion") == 2 and parsed.get("guideSHA256") == expected_sha
           and parsed.get("guide") == guide.read_text(encoding="utf-8")
           and parsed.get("appVersion") and parsed.get("build"), out + err)
        code, parsed, out, err = run_cli(cli, data_dir, ["help", "--json"])
        names = {c.get("name"): c for c in (parsed or {}).get("commands", [])}
        ok("B-23 help --json capability schema", code == 0 and parsed and parsed.get("ok") is True
           and {"skill", "help", "open", "tabs", "navigate"} <= set(names)
           and names.get("tabs", {}).get("requiresControl") is True
           and names.get("skill", {}).get("requiresControl") is False, parsed)
        code, parsed, out, err = run_cli(cli, data_dir, ["skill", "--bogus"])
        ok("B-23 skill bad arg exit 2", code == 2, f"{code} {out} {err}")
        code, parsed, out, err = run_cli(cli, data_dir, ["version", "--json"])
        ok("B-23 version unchanged", code == 0 and parsed and parsed.get("ok") is True
           and parsed.get("appVersion"), out + err)
    finally:
        shutil.rmtree(data_dir, ignore_errors=True)


def area_promotion_reminder_slots():
    today = datetime.date.today()
    wd = (today.isoweekday() % 7) + 1
    other = (wd % 7) + 1
    title = f"V0950 Reminder {uuid.uuid4().hex[:6]}"
    try:
        call("POST", "/diag/promotion-reminder/reset", {"clearConfig": True})
        post = call("POST", "/promotion/post", {
            "platform": "X", "title": title, "body": "reminder fixture",
            "status": "draft", "plannedFor": today.isoformat()})
        ok("P-22 draft fixture", post.get("ok") is True or bool((post.get("post") or {}).get("id")), post)
        bad = call("POST", "/promotion/reminders", {"enabled": True, "slots": [
            {"hour": h, "minute": 0} for h in (1, 2, 3, 4, 5)], "weekdays": [wd]})
        ok("P-22 max 4 slots rejected", bad.get("ok") is False and bad.get("code") == "too-many-slots", bad)
        dup = call("POST", "/promotion/reminders", {"enabled": True, "slots": [
            {"hour": 9, "minute": 0}, {"hour": 9, "minute": 0}], "weekdays": [wd]})
        ok("P-22 duplicate slot rejected", dup.get("ok") is False and dup.get("code") == "duplicate-slot", dup)
        badw = call("POST", "/promotion/reminders", {"enabled": True, "slots": [
            {"hour": 9, "minute": 0}], "weekdays": [9]})
        ok("P-22 invalid weekday rejected", badw.get("ok") is False and badw.get("code") == "invalid-weekday", badw)
        saved = call("POST", "/promotion/reminders", {
            "enabled": True,
            "slots": [{"id": "am", "hour": 0, "minute": 0}, {"id": "pm", "hour": 23, "minute": 59}],
            "weekdays": [wd]})
        cfg = saved.get("config") or {}
        ok("P-22 multi-slot config saved", saved.get("ok") is True and cfg.get("enabled") is True
           and len(cfg.get("slots") or []) == 2 and cfg.get("weekdays") == [wd], saved)
        got = call("GET", "/promotion/reminders")
        ok("P-22 config readable", len((got.get("config") or {}).get("slots") or []) == 2, got)
        now = time.mktime(datetime.datetime.combine(today, datetime.time(12, 0)).timetuple())
        ev = call("POST", "/diag/promotion-reminder/evaluate", {"now": now, "force": True, "slotID": "am"})
        handled = (ev.get("state") or {}).get("handledSlotKeys") or []
        ok("P-22 first slot notified + handled key", ev.get("runOutcome") == "notified"
           and f"{today.isoformat()}#am" in handled, ev)
        again = call("POST", "/diag/promotion-reminder/evaluate", {"now": now, "force": True, "slotID": "am"})
        ok("P-22 same slot dedup", again.get("runOutcome") == "already-evaluated", again)
        pm = call("POST", "/diag/promotion-reminder/evaluate", {"now": now, "force": True, "slotID": "pm"})
        ok("P-22 second slot same day", pm.get("runOutcome") == "notified", pm)
        skipped = call("POST", "/promotion/reminders", {"enabled": True, "slots": [
            {"id": "am", "hour": 0, "minute": 0}], "weekdays": [other]})
        ok("P-22 weekday mask update", skipped.get("ok") is True, skipped)
        call("POST", "/diag/promotion-reminder/reset", {"clearConfig": False})
        off = call("POST", "/diag/promotion-reminder/evaluate", {"now": now, "force": True, "slotID": "am"})
        ok("P-22 weekday-skipped", off.get("runOutcome") == "weekday-skipped", off)
    finally:
        call("POST", "/promotion/reminders", {"enabled": False, "slots": [{"id": "am", "hour": 9, "minute": 0}], "weekdays": [1, 2, 3, 4, 5, 6, 7]})
        call("POST", "/diag/promotion-reminder/reset", {"clearConfig": True})


def area_schedule_timezone_batch():
    tag = uuid.uuid4().hex[:6]
    n1, n2 = f"v0950-tz-{tag}-a", f"v0950-tz-{tag}-b"
    try:
        c1 = call("POST", "/agent/tasks/create", {"name": n1, "prompt": "probe", "hour": 23, "minute": 30})
        c2 = call("POST", "/agent/tasks/create", {"name": n2, "prompt": "probe", "hour": 9, "minute": 0})
        ok("W-22 create tasks", c1.get("ok") is True and c2.get("ok") is True, [c1, c2])
        tasks = (call("GET", "/agent/tasks").get("tasks") or [])
        t1 = next((t for t in tasks if t.get("name") == n1), None)
        id1 = (t1 or {}).get("id")
        ok("W-22 created task readable with id", bool(id1) and bool((t1 or {}).get("recurrence")), t1)
        if not id1:
            return
        bad = call("POST", "/agent/schedules/timezone/preview", {
            "names": [n1], "setTimeZone": True, "timeZone": "Mars/Base"})
        ok("W-22 invalid timezone rejected", bad.get("ok") is False and bad.get("code") == "invalid-timezone", bad)
        bad2 = call("POST", "/agent/schedules/timezone/preview", {"names": [n1], "shiftMinutes": 7})
        ok("W-22 invalid shift rejected", bad2.get("ok") is False and bad2.get("code") == "invalid-shift", bad2)
        prev = call("POST", "/agent/schedules/timezone/preview", {
            "taskIDs": [id1], "setTimeZone": True, "timeZone": "Asia/Shanghai", "shiftMinutes": 30})
        plan = prev.get("items") or []
        ok("W-22 preview plan", prev.get("ok") is True and prev.get("planHash") and len(plan) == 1
           and plan[0].get("action") == "update" and plan[0].get("newRecurrence")
           and "00:00" in str(plan[0].get("newRecurrence")), prev)
        ap = call("POST", "/agent/schedules/timezone/apply", {
            "planID": prev.get("planID"), "planHash": prev.get("planHash")})
        ok("W-22 apply atomic + undo token", ap.get("ok") is True and ap.get("updated") == 1
           and ap.get("undoToken"), ap)
        stale = call("POST", "/agent/schedules/timezone/apply", {
            "planID": prev.get("planID"), "planHash": prev.get("planHash")})
        ok("W-22 plan single-use", stale.get("ok") is False and stale.get("code") in ("plan-stale", "plan-not-found"), stale)
        undone = call("POST", "/agent/schedules/timezone/undo", {"undoToken": ap.get("undoToken")})
        ok("W-22 undo restores", undone.get("ok") is True and undone.get("restored") == 1, undone)
        again = call("POST", "/agent/schedules/timezone/undo", {"undoToken": ap.get("undoToken")})
        ok("W-22 undo single-use", again.get("ok") is False and again.get("code") == "undo-missing", again)
    finally:
        for name in (n1, n2):
            call("POST", "/agent/tasks/remove", {"name": name})


def area_video_colorlook_library():
    tag = uuid.uuid4().hex[:6]
    try:
        call("POST", "/diag/video-colorlook-library/reset", {})
        call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        ready = wait_until(lambda: call("POST", "/video/edit", {"action": "state"}),
                           lambda s: s.get("ok") is True, timeout=25)
        ok("V-22 VideoPro editor ready", (ready or {}).get("ok") is True, ready)
        if not (ready or {}).get("ok"):
            return
        call("POST", "/video/edit", {"action": "new"})
        a = call("POST", "/video/edit", {"action": "addtext", "text": "A", "at": 0, "duration": 2})
        b = call("POST", "/video/edit", {"action": "addtext", "text": "B", "at": 2, "duration": 2})
        st = call("POST", "/video/edit", {"action": "state"})
        clips = [c.get("id") for c in st.get("clips") or []]
        ok("V-22 two clips", a.get("ok") is True and b.get("ok") is True and len(clips) >= 2, st.get("clips"))
        if len(clips) < 2:
            return
        call("POST", "/video/edit", {"action": "color", "op": "set", "id": clips[0], "exposure": 0.5})
        name = f"Global Warm {tag}"
        saved = call("POST", "/video/color-look-library/save", {"name": name, "clipID": clips[0]})
        lid = saved.get("id")
        ok("V-22 save clip grade to global library", saved.get("ok") is True and lid
           and saved.get("count") == 1 and saved.get("lutStatus") == "none", saved)
        listed = call("GET", "/video/color-look-library")
        ok("V-22 library list", listed.get("ok") is True and listed.get("count") == 1
           and (listed.get("looks") or [{}])[0].get("name") == name, listed)
        dup = call("POST", "/video/color-look-library/save", {"name": name.lower(), "clipID": clips[0]})
        ok("V-22 duplicate rejected", dup.get("ok") is False and dup.get("code") == "duplicate-name", dup)
        neutral = call("POST", "/video/color-look-library/save", {"name": "Neutral", "clipID": clips[1]})
        ok("V-22 neutral grade rejected", neutral.get("ok") is False and neutral.get("code") == "neutral-grade", neutral)
        renamed = call("POST", "/video/color-look-library/rename", {"id": lid, "newName": name + " X"})
        ok("V-22 rename", renamed.get("ok") is True and renamed.get("name") == name + " X", renamed)
        copied = call("POST", "/video/color-look-library/copy-to-project", {"id": lid})
        ok("V-22 copy to project", copied.get("ok") is True and (copied.get("look") or {}).get("id") != lid, copied)
        body = call("POST", "/video/color-look-library/apply", {"id": lid, "clipIDs": clips})
        ok("V-22 apply to text-only returns failure zero-write", body.get("ok") is False, body)
        removed = call("POST", "/video/color-look-library/remove", {"id": lid})
        ok("V-22 remove", removed.get("ok") is True and removed.get("count") == 0, removed)
    finally:
        call("POST", "/diag/video-colorlook-library/reset", {})


def make_png1():
    sig = b"\x89PNG\r\n\x1a\n"
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    ihdr = struct.pack(">IIBBBBB", 1, 1, 8, 6, 0, 0, 0)
    raw = b"\x00\xff\x00\x00\xff"
    return sig + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b"")


def area_image_preset_pack_v2():
    work = pathlib.Path(tempfile.mkdtemp(prefix="v0950-preset-v2-"))
    try:
        # seed legacy stores through existing v1 import and watermark DEBUG fixture
        seed = work / "seed-v1.json"
        seed.write_text(json.dumps({
            "schema": "desire-image-presets/1", "exportedAt": "2026-12-22T00:00:00Z",
            "appVersion": "test",
            "presets": {
                "adjust": [],
                "export": [{"name": "Web Export", "format": "png", "quality": 0.9, "scale": 1,
                            "profile": "preserve", "bitDepth": 0, "dpi": 0, "outputSharpen": 0}],
                "text": [],
                "brush": [],
            },
        }), encoding="utf-8")
        imported = call("POST", "/image/presets/import/apply", {"path": str(seed), "conflictPolicy": "rename"})
        ok("I-21 seed v1 export preset", imported.get("ok") is True, imported)
        call("POST", "/diag/image-batch-watermark/preset", {
            "action": "save", "name": "Text Mark", "params": {"kind": "text", "text": "wm"}})
        png = work / "logo.png"
        png.write_bytes(make_png1())
        img_preset = call("POST", "/diag/image-batch-watermark/preset", {
            "action": "save", "name": "Logo Mark",
            "params": {"kind": "image", "imagePath": str(png)}})
        ok("I-21 seed image watermark preset", img_preset.get("ok") is True, img_preset)
        exp = call("POST", "/image/presets/pack/v2/export", {"parent": str(work)})
        path = pathlib.Path(str(exp.get("path") or ""))
        ok("I-21 v2 export directory + counts", exp.get("ok") is True and path.is_dir()
           and (path / "manifest.json").is_file() and (path / "presets.json").is_file()
           and (path / "images").is_dir() and exp.get("assetCount") == 1
           and (exp.get("counts") or {}).get("export") == 1
           and (exp.get("counts") or {}).get("watermark") == 2, exp)
        manifest = json.loads((path / "manifest.json").read_text()) if path.is_dir() and (path / "manifest.json").is_file() else {}
        asset_files = sorted((path / "images").glob("*")) if (path / "images").is_dir() else []
        ok("I-21 v2 schema manifest + image asset", manifest.get("schema") == "desire-image-presets/2"
           and manifest.get("counts", {}).get("total") == 3
           and len(manifest.get("assets") or []) == 1 and len(asset_files) == 1, manifest)
        ver = call("POST", "/image/presets/pack/v2/verify", {"path": str(path)})
        ok("I-21 v2 verify", ver.get("ok") is True and ver.get("valid") is True
           and ver.get("assetCount") == 1 and ver.get("sourceSchema") == "desire-image-presets/2", ver)
        prev = call("POST", "/image/presets/pack/v2/preview", {"path": str(path), "policy": "rename"})
        items = prev.get("items") or []
        ok("I-21 v2 preview conflicts", prev.get("ok") is True and prev.get("planID")
           and prev.get("assetCount") == 1 and len(items) == 3
           and any(i.get("section") == "watermark" and i.get("action") == "rename" for i in items), prev)
        ap = call("POST", "/image/presets/pack/v2/apply", {
            "planID": prev.get("planID"), "planHash": prev.get("planHash")})
        ok("I-21 v2 apply", ap.get("ok") is True and ap.get("undoAvailable") is True, ap)
        prelist = call("POST", "/diag/image-batch-watermark/preset", {"action": "list"}).get("presets") or []
        ok("I-21 v2 apply keeps image preset", any(p.get("name") == "Logo Mark (Imported)" for p in prelist), prelist)
        again = call("POST", "/image/presets/pack/v2/apply", {
            "planID": prev.get("planID"), "planHash": prev.get("planHash")})
        ok("I-21 v2 plan single-use/stale", again.get("ok") is False and again.get("code") in ("plan-not-found", "plan-stale"), again)
        undo = call("POST", "/image/presets/pack/v2/undo", {})
        ok("I-21 v2 undo", undo.get("ok") is True and undo.get("restoredCount", 0) >= 3, undo)
        undo2 = call("POST", "/image/presets/pack/v2/undo", {})
        ok("I-21 undo single-use", undo2.get("ok") is False and undo2.get("code") == "undo-missing", undo2)
    finally:
        shutil.rmtree(work, ignore_errors=True)


def make_xlsx(path, extra_chart=False):
    ct = ('<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
          '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
          '</Types>')
    rels = ('<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>')
    workbook = ('<?xml version="1.0" encoding="UTF-8"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
                'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
                '<sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets>'
                '<definedNames><definedName name="Total">SUM(Sheet1!A1:A2)</definedName></definedNames></workbook>')
    wrels = ('<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
             '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>')
    sheet = ('<?xml version="1.0" encoding="UTF-8"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
             '<sheetData><row r="1"><c r="A1"><v>1</v></c><c r="B1"><f>SUM(Sheet1!A1:A1)</f><v>1</v></c>'
             '<c r="C1" t="inlineStr"><is><t>Sheet1!A1</t></is></c></row></sheetData></worksheet>')
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", ct)
        z.writestr("_rels/.rels", rels)
        z.writestr("xl/workbook.xml", workbook)
        z.writestr("xl/_rels/workbook.xml.rels", wrels)
        z.writestr("xl/worksheets/sheet1.xml", sheet)
        if extra_chart:
            z.writestr("xl/charts/chart1.xml", '<chart><c:f>Sheet1!$A$1</c:f></chart>')


def area_xlsx_sheet_formula_rename():
    work = pathlib.Path(tempfile.mkdtemp(prefix="v0950-xlsx-"))
    try:
        good = work / "formula.xlsx"
        make_xlsx(good)
        res = call("POST", "/documents/spreadsheet/sheet-op", {
            "path": str(good), "op": "rename", "sheet": 1, "name": "Sales"})
        fr = res.get("formulaRewrite") or {}
        ok("O-23 rename rewrites formulas", res.get("ok") is True and fr.get("rewrittenReferences") == 2, res)
        if not res.get("ok"):
            return
        with zipfile.ZipFile(good) as z:
            wb = z.read("xl/workbook.xml").decode()
            sh = z.read("xl/worksheets/sheet1.xml").decode()
        ok("O-23 workbook/definedName rewritten", "'Sales'!A1" in wb and "Sheet1!" not in wb.replace("Sheet1!A1", ""), wb)
        ok("O-23 sheet formula rewritten, literal untouched", "SUM('Sales'!A1:A1)" in sh and "<t>Sheet1!A1</t>" in sh, sh)
        bad = work / "chart.xlsx"
        make_xlsx(bad, extra_chart=True)
        before = bad.read_bytes()
        rej = call("POST", "/documents/spreadsheet/sheet-op", {
            "path": str(bad), "op": "rename", "sheet": 1, "name": "Sales"})
        ok("O-23 chart reference rejected zero-write", rej.get("ok") is False
           and rej.get("code") == "formula-unsupported" and bad.read_bytes() == before, rej)
    finally:
        shutil.rmtree(work, ignore_errors=True)


def area_approval_change_preview():
    tag = uuid.uuid4().hex[:6]
    name = f"v0950-plan-{tag}"
    try:
        call("POST", "/diag/action-plan/reset", {})
        prev = call("POST", "/diag/action-plan/preview", {"tool": "saveSkill", "arguments": {
            "name": "Demo Skill", "description": "demo", "instructions": "echo SECRET_INSTRUCTIONS"}})
        ok("A-21 debug preview shape", prev.get("ok") is True and prev.get("planHash")
           and prev.get("target") == "Demo Skill" and prev.get("changes")
           and "SECRET_INSTRUCTIONS" not in json.dumps(prev), prev)
        secret = call("POST", "/diag/action-plan/preview", {"tool": "remember", "arguments": {
            "fact": "my password=hunter2", "category": "fact"}})
        ok("A-21 sensitive preview redacted", secret.get("ok") is True
           and "hunter2" not in json.dumps(secret), secret)
        ok("A-21 unenforced tool rejected", call("POST", "/diag/action-plan/preview", {
            "tool": "listTabs", "arguments": {}}).get("ok") is False)
        sim = call("POST", "/approvals/simulate", {
            "tool": "scheduleTask", "risk": "sideEffect",
            "arguments": json.dumps({"name": name, "prompt": "probe", "everyMinutes": 30})})
        ok("A-21 simulate arms pending", sim.get("ok") is True, sim)
        pending = wait_until(lambda: call("GET", "/agent/approvals"),
                             lambda p: p.get("pending") is True, timeout=10)
        plan = (pending or {}).get("actionPlan") or {}
        ok("A-21 pending exposes actionPlan", (pending or {}).get("pending") is True
           and plan.get("toolName") == "scheduleTask" and plan.get("planHash"), pending)
        # Change the target state between preview and approval -> plan-stale zero write.
        call("POST", "/agent/tasks/create", {"name": name, "prompt": "other", "minutes": 30})
        resolved = call("POST", "/agent/approvals/resolve", {"decision": "allowOnce"})
        ok("A-21 resolve stale responds ok", resolved.get("ok") is True, resolved)
        hist = call("GET", "/approvals/history?count=5")
        rows = hist.get("history") or []
        ok("A-21 stale recorded in history", any("plan-stale" in str(r.get("decision", "")) for r in rows), rows)
        # Reject turn-level approval for a plan-backed pending action.
        sim2 = call("POST", "/approvals/simulate", {
            "tool": "scheduleTask", "risk": "sideEffect",
            "arguments": json.dumps({"name": name + "-2", "prompt": "probe", "everyMinutes": 30})})
        pending2 = wait_until(lambda: call("GET", "/agent/approvals"),
                              lambda p: p.get("pending") is True, timeout=10)
        bad = call("POST", "/agent/approvals/resolve", {"decision": "allowTurn"})
        ok("A-21 bridge rejects allowTurn for plan action", bad.get("ok") is False
           and bad.get("code") == "plan-requires-once", bad)
        call("POST", "/agent/approvals/resolve", {"decision": "deny"})
        call("POST", "/diag/action-plan/reset", {})
    finally:
        call("POST", "/agent/tasks/remove", {"name": name})


class SnapshotFixture(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        body = ("""<!doctype html><html><head><meta charset='utf-8'><title>Scope Fixture</title>
        <style>body{margin:0;font-family:sans-serif} #far{position:absolute;top:3200px;height:40px}</style></head>
        <body><button id='topbtn'>Top Action</button>
        <input name='email' aria-label='Email'>
        <button aria-label='Dup'>Dup A</button><button aria-label='Dup'>Dup B</button>
        <div style='height:3200px'></div>
        <button id='far'>Far Action</button></body></html>""").encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def area_page_snapshot_scope():
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), SnapshotFixture)
    port = server.server_address[1]
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        call("POST", "/new-tab", {"url": f"http://127.0.0.1:{port}/"})
        wait_until(lambda: call("GET", "/state"),
                   lambda s: any(f":{port}/" in str(t.get("url", "")) for w in s.get("windows", []) for t in w.get("tabs", [])),
                   timeout=15)
        def direct(tool, args):
            return call("POST", "/diag/tool-direct", {"tool": tool, "args": args})
        vp = direct("getPageSnapshot", {"scope": "viewport", "maxChars": 5000, "maxElements": 20, "refresh": True})
        vtext = vp.get("result") or ""
        ok("F-22 viewport snapshot scope/schema", vp.get("ok") is True
           and "desire-page-snapshot/2" in vtext and '"kind":"viewport"' in vtext
           and "#topbtn" in vtext and "Top Action" in vtext, vtext[:700])
        ok("F-22 viewport excludes far element", "Far Action" not in vtext and "#far" not in vtext, vtext[:500])
        refs1 = re.findall(r"e\d+@g\d+", vtext)
        old_ref = refs1[0] if refs1 else ""
        ok("F-22 generation ref/locator unique", bool(old_ref)
           and "locator" in vtext and "[name=" in vtext, vtext[:700])
        full = direct("getPageSnapshot", {"scope": "full_page", "maxChars": 8000, "maxElements": 30, "refresh": True})
        ftext = full.get("result") or ""
        ok("F-22 full_page includes far", full.get("ok") is True and "#far" in ftext
           and '"kind":"full_page"' in ftext and "Far Action" in ftext, ftext[-500:])
        refs_full = re.findall(r"[ef]\d+@g\d+", ftext)
        root_ref = next((r for r in refs_full if r.startswith("e")), "")
        if root_ref:
            sub = direct("getPageSnapshot", {
                "scope": "subtree", "rootRef": root_ref, "maxChars": 2000, "maxElements": 10, "refresh": True})
            stext = sub.get("result") or ""
            ok("F-22 subtree rooted snapshot", sub.get("ok") is True and "desire-page-snapshot/2" in stext
               and '"kind":"subtree"' in stext, stext[:600])
        else:
            ok("F-22 subtree rooted snapshot", False, "no root ref")
        stale = direct("click", {"ref": old_ref})
        ok("F-22 stale ref rejected", "stale-ref" in str(stale.get("result") or ""), stale)
        bad_scope = direct("getPageSnapshot", {"scope": "subtree"})
        ok("F-22 subtree without root rejected", "invalid-scope" in str(bad_scope.get("result") or ""), bad_scope)
        bad_ref = direct("getPageSnapshot", {"scope": "subtree", "rootRef": "e1"})
        ok("F-22 legacy rootRef rejected", "stale-ref" in str(bad_ref.get("result") or ""), bad_ref)
    finally:
        server.shutdown()
        server.server_close()


AREAS = {
    "cli-skill": area_cli_skill,
    "promotion-reminder-slots": area_promotion_reminder_slots,
    "schedule-timezone-batch": area_schedule_timezone_batch,
    "video-colorlook-library": area_video_colorlook_library,
    "image-preset-pack-v2": area_image_preset_pack_v2,
    "xlsx-sheet-formula-rename": area_xlsx_sheet_formula_rename,
    "approval-change-preview": area_approval_change_preview,
    "page-snapshot-scope": area_page_snapshot_scope,
}


def main():
    only = []
    if "--only" in sys.argv:
        i = sys.argv.index("--only")
        only = [sys.argv[i + 1]] if i + 1 < len(sys.argv) else []
    if not guard_single_dev_instance():
        return 3
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例")
        return 2
    for name, fn in AREAS.items():
        if only and name not in only:
            continue
        try:
            fn()
        except Exception as exc:
            ok(f"{name} exception", False, repr(exc))
    failed = [l for l, p in checks if not p]
    print(f"\nv0.9.50 E2E ({','.join(only) or 'all'}): {len(checks)-len(failed)}/{len(checks)} 通过")
    for l in failed:
        print("  ✗", l)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
