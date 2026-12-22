#!/usr/bin/env python3
"""v0.9.49 新功能定向 E2E（封闭实例，全自动；可选 --only <area>）：
bookmark-health-report / agent-draft-center / dpp-adapter-update-prefs /
workflow-schedule-recurrence / video-color-look-batch /
image-watermark-preset-pack / xlsx-sheet-visibility / promotion-calendar-reminders
"""
import base64
import datetime
import hashlib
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
import zipfile
import http.server

ROOT = pathlib.Path(__file__).resolve().parents[1]
BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
ONLY = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:420]}"), flush=True)


def call(method, path, body=None, timeout=60):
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


def wait_until(fn, pred, timeout=20, interval=0.25):
    end = time.time() + timeout
    value = None
    while time.time() < end:
        value = fn()
        if pred(value):
            return value
        time.sleep(interval)
    return value


def sha_bytes(data):
    return hashlib.sha256(data).hexdigest()


def flatten_bookmarks(nodes):
    out = []
    for n in nodes or []:
        if n.get("url"):
            out.append(n)
        out.extend(flatten_bookmarks(n.get("children")))
    return out


def run_b22(work):
    tag = uuid.uuid4().hex[:8]
    url = f"http://127.0.0.1:1/v0949-{tag}"
    title = f"v0949-dead-{tag}"
    bid = None
    try:
        call("POST", "/bookmarks/add", {"title": title, "url": url})
        tree = flatten_bookmarks(call("GET", "/bookmarks?tree=1").get("tree") or [])
        bid = next((e.get("id") for e in tree if e.get("title") == title), None)
        ok("B-22 bookmark fixture added", bool(bid), tree[-2:])
        bad = call("POST", "/bookmarks/health/schedule", {"enabled": True, "limit": 77})
        ok("B-22 invalid schedule rejected", bad.get("ok") is False and bad.get("code") == "invalid-schedule", bad)
        saved = call("POST", "/bookmarks/health/schedule",
                     {"enabled": True, "frequency": "daily", "hour": 0, "minute": 0, "limit": 50})
        ok("B-22 schedule saved", saved.get("ok") is True
           and (saved.get("schedule") or {}).get("enabled") is True
           and (saved.get("schedule") or {}).get("limit") == 50, saved)
        got = call("GET", "/bookmarks/health/schedule")
        ok("B-22 schedule readable", got.get("ok") is True
           and (got.get("schedule") or {}).get("frequency") == "daily", got)
        run = call("POST", "/diag/bookmark-health/run-scheduled", {})
        ok("B-22 scheduled run started", run.get("ok") is True, run)
        health = wait_until(lambda: call("GET", "/bookmarks/health"),
                            lambda h: h.get("running") is False and (h.get("lastReportAt") or 0) > 0,
                            timeout=20)
        ok("B-22 checker produced report", health.get("running") is False
           and float(health.get("lastReportAt") or 0) > 0, health)
        sched = wait_until(lambda: call("GET", "/bookmarks/health/schedule"),
                           lambda s: (s.get("schedule") or {}).get("lastRunOutcome") == "completed",
                           timeout=10)
        ok("B-22 schedule recorded completion", (sched.get("schedule") or {}).get("lastRunOutcome") == "completed", sched)
        out = pathlib.Path(work) / "health.json"
        exp = call("POST", "/bookmarks/health/report", {"path": str(out)})
        ok("B-22 report exported", exp.get("ok") is True and out.is_file()
           and len(str(exp.get("sha256") or "")) == 64
           and exp.get("dead", 0) >= 1, exp)
        if out.is_file():
            obj = json.loads(out.read_text(encoding="utf-8"))
            ok("B-22 report schema/entries", obj.get("schema") == "desire-bookmark-health/1"
               and len(obj.get("entries") or []) == obj.get("deadCount", -1) + obj.get("redirectedCount", -1)
               and any(e.get("url") == url and e.get("status") == "dead" for e in obj.get("entries") or [])
               and len(str(obj.get("contentHash") or "")) == 64, obj)
        exists = call("POST", "/bookmarks/health/report", {"path": str(out)})
        ok("B-22 output-exists without overwrite", exists.get("ok") is False and exists.get("code") == "output-exists", exists)
        no_confirm = call("POST", "/bookmarks/health/report", {"path": str(out), "overwrite": True})
        ok("B-22 overwrite needs confirm", no_confirm.get("ok") is False and no_confirm.get("code") == "confirm-required", no_confirm)
        overwrite = call("POST", "/bookmarks/health/report", {"path": str(out), "overwrite": True, "confirm": True})
        ok("B-22 overwrite keeps backup", overwrite.get("ok") is True and pathlib.Path(str(out) + ".bak").is_file(), overwrite)
        bad_path = call("POST", "/bookmarks/health/report", {"path": str(work)})
        ok("B-22 folder path rejected", bad_path.get("ok") is False and bad_path.get("code") == "invalid-path", bad_path)
        tree2 = flatten_bookmarks(call("GET", "/bookmarks?tree=1").get("tree") or [])
        ok("B-22 report never mutates bookmark", any(e.get("id") == bid and e.get("url") == url for e in tree2))
    finally:
        call("POST", "/bookmarks/health/schedule", {"enabled": False, "limit": 100})
        if bid:
            call("POST", "/bookmarks/remove", {"id": bid})


def run_a20():
    ids = []
    try:
        call("POST", "/diag/conversation-drafts", {"action": "clear"})
        seed = call("POST", "/diag/conversation-drafts",
                    {"action": "seed", "title": "v0949-draft-rich", "draft": "Half draft v0949",
                     "queued": ["queue one", "queue two"], "rich": True, "quote": True})
        ok("A-20 rich draft fixture seeded", seed.get("ok") is True and seed.get("conversationID"), seed)
        if not seed.get("conversationID"):
            return
        cid = seed["conversationID"]; ids.append(cid)
        legacy = call("POST", "/diag/conversation-drafts",
                      {"action": "seed", "title": "v0949-draft-legacy", "queued": ["old a", "old b"], "legacy": True})
        ok("A-20 legacy fixture seeded", legacy.get("ok") is True, legacy)
        if legacy.get("conversationID"):
            ids.append(legacy["conversationID"])
        listed = call("GET", "/agent/drafts?query=v0949-draft")
        raw = json.dumps(listed, ensure_ascii=False)
        row = next((r for r in listed.get("items") or [] if r.get("conversationID") == cid), None)
        ok("A-20 list previews/counts only", listed.get("ok") is True and row is not None
           and row.get("hasDraft") is True and row.get("queuedCount") == 2
           and row.get("draftImageCount") == 1 and row.get("draftAttachmentCount") == 1
           and "Half draft" in str(row.get("draftPreview") or "")
           and "base64" not in raw and "SECRET_ATTACHMENT_BODY" not in raw, listed)
        leg = next((r for r in listed.get("items") or [] if r.get("title") == "v0949-draft-legacy"), None)
        ok("A-20 legacy queued recognized", leg is not None and leg.get("queuedCount") == 2
           and not leg.get("hasDraft"), leg)
        no_confirm = call("POST", "/agent/drafts/discard",
                          {"conversationID": cid, "mode": "all", "confirm": False})
        ok("A-20 discard needs confirm", no_confirm.get("ok") is False and no_confirm.get("code") == "confirm-required", no_confirm)
        d1 = call("POST", "/agent/drafts/discard",
                  {"conversationID": cid, "mode": "draft", "confirm": True})
        ok("A-20 discard draft keeps queue", d1.get("ok") is True and d1.get("draft") is True
           and d1.get("queued") == 0, d1)
        after1 = call("GET", "/agent/drafts?query=v0949-draft")
        row1 = next((r for r in after1.get("items") or [] if r.get("conversationID") == cid), None)
        ok("A-20 queue remains", row1 is not None and row1.get("hasDraft") is False
           and row1.get("queuedCount") == 2, row1)
        d2 = call("POST", "/agent/drafts/discard",
                  {"conversationID": cid, "mode": "queue", "confirm": True})
        ok("A-20 discard queue", d2.get("ok") is True and d2.get("queued") == 2, d2)
        after2 = call("GET", "/agent/drafts?query=v0949-draft")
        ok("A-20 cleared conversation disappears",
           not any(r.get("conversationID") == cid for r in after2.get("items") or []), after2)
        if legacy.get("conversationID"):
            dl = call("POST", "/agent/drafts/discard",
                      {"conversationID": legacy["conversationID"], "mode": "all", "confirm": True})
            ok("A-20 legacy queue cleared", dl.get("ok") is True and dl.get("queued") == 2, dl)
        bad = call("POST", "/agent/drafts/discard",
                   {"conversationID": str(uuid.uuid4()), "mode": "all", "confirm": True})
        ok("A-20 missing conversation rejected", bad.get("ok") is False
           and bad.get("code") == "conversation-not-found", bad)
    finally:
        call("POST", "/diag/conversation-drafts", {"action": "clear"})


def run_f20(work):
    name = f"v0949-e2e-{uuid.uuid4().hex[:6]}"
    path = pathlib.Path(work) / f"{name}.json"
    path.write_text(json.dumps({"format": "desire/adapter-1", "name": name,
                                "hosts": ["example.com"], "version": 2,
                                "protocolBody": {"protocolVersion": "desire/1"}}), encoding="utf-8")
    imported = False
    try:
        imp = call("POST", "/dpp/adapters/import", {"path": str(path)})
        imported = imp.get("ok") is True
        ok("F-20 adapter fixture imported", imported, imp)
        if not imported:
            return
        digest = "a" * 64
        bad = call("POST", "/dpp/adapters/update-prefs", {"action": "ignore", "name": name, "digest": "xyz"})
        ok("F-20 invalid digest rejected", bad.get("ok") is False and bad.get("code") == "invalid-digest", bad)
        missing = call("POST", "/dpp/adapters/update-prefs", {"action": "ignore", "name": "no-" + name, "digest": digest})
        ok("F-20 missing adapter rejected", missing.get("ok") is False and missing.get("code") == "adapter-not-found", missing)
        ignored = call("POST", "/dpp/adapters/update-prefs", {"action": "ignore", "name": name, "digest": digest, "version": 2})
        row = next((r for r in ignored.get("ignored") or [] if r.get("name") == name), None)
        ok("F-20 ignore persisted", ignored.get("ok") is True and row is not None
           and row.get("digest") == digest and row.get("version") == 2, ignored)
        got = call("GET", "/dpp/adapters/update-prefs")
        ok("F-20 ignore readable", any(r.get("name") == name and r.get("digest") == digest
                                      for r in got.get("ignored") or []), got)
        cleared = call("POST", "/dpp/adapters/update-prefs", {"action": "clear", "name": name})
        ok("F-20 clear ignore", cleared.get("ok") is True
           and not any(r.get("name") == name for r in cleared.get("ignored") or []), cleared)
        cleared2 = call("POST", "/dpp/adapters/update-prefs", {"action": "clear", "name": name})
        ok("F-20 clear idempotent", cleared2.get("ok") is True, cleared2)
    finally:
        if imported:
            call("POST", "/dpp/adapters/update-prefs", {"action": "clear", "name": name})
            call("POST", "/dpp/adapters/remove", {"name": name})


def run_w21(work):
    class H(http.server.BaseHTTPRequestHandler):
        def log_message(self, *args): pass
        def do_GET(self):
            body = b"<html><body><button id='more'>Load more</button><div id='out'></div></body></html>"
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{server.server_address[1]}"
    wf_id = None; wf_name = None
    try:
        call("POST", "/navigate", {"url": base + "/main"})
        time.sleep(1.0)
        tpl = call("POST", "/workflow/template", {"template": "load-more", "url": base + "/main"})
        row = tpl.get("workflow") or {}
        wf_id, wf_name = row.get("id"), row.get("name")
        ok("W-21 fixture workflow created", bool(wf_id and wf_name), tpl)
        if not wf_id:
            return
        decl = [{"name": "city", "description": "City", "defaultValue": "Beijing",
                 "required": True, "type": "string"}]
        call("POST", "/workflow/edit", {"name": wf_name, "op": "inputs", "inputs": decl})
        spec1 = {"kind": "weekly", "weekday": 2, "hour": 9, "minute": 30}
        trig_dir = pathlib.Path(work) / "trigger-watch"
        trig_dir.mkdir(parents=True, exist_ok=True)
        s1 = call("POST", "/workflow/schedule",
                  {"name": wf_name, "schedule": spec1, "inputs": {"city": "Shanghai"},
                   "trigger": {"kind": "folder", "value": str(trig_dir)}})
        ok("W-21 weekly structured schedule", s1.get("ok") is True
           and (s1.get("schedule") or {}).get("kind") == "weekly"
           and (s1.get("schedule") or {}).get("weekday") == 2, s1)
        task_id = s1.get("taskID")
        rows = call("GET", "/workflow/schedules").get("schedules") or []
        r1 = next((r for r in rows if r.get("workflowID") == wf_id), None)
        ok("W-21 weekly schedule reads back", r1 is not None and r1.get("taskID") == task_id
           and (r1.get("schedule") or {}).get("kind") == "weekly"
           and (r1.get("schedule") or {}).get("minute") == 30
           and (r1.get("inputs") or {}).get("city") == "Shanghai"
           and r1.get("hasTrigger") is True, r1)
        spec2 = {"kind": "monthly", "day": 15, "hour": 14, "minute": 5}
        s2 = call("POST", "/workflow/schedule",
                  {"name": wf_name, "schedule": spec2, "inputs": {"city": "Shanghai"}})
        ok("W-21 update monthly keeps task id/trigger", s2.get("ok") is True
           and s2.get("taskID") == task_id, s2)
        rows2 = call("GET", "/workflow/schedules").get("schedules") or []
        r2 = next((r for r in rows2 if r.get("workflowID") == wf_id), None)
        ok("W-21 monthly schedule + trigger preserved", r2 is not None
           and (r2.get("schedule") or {}).get("kind") == "monthly"
           and (r2.get("schedule") or {}).get("day") == 15
           and r2.get("hasTrigger") is True, r2)
        past = (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(hours=1)).strftime("%Y-%m-%dT%H:%M:%SZ")
        bad_once = call("POST", "/workflow/schedule", {"name": wf_name, "schedule": {"kind": "once", "at": past}})
        ok("W-21 past one-time rejected", bad_once.get("ok") is False and bad_once.get("code") == "once-in-past", bad_once)
        bad_week = call("POST", "/workflow/schedule", {"name": wf_name, "schedule": {"kind": "weekly", "weekday": 0, "hour": 9, "minute": 0}})
        ok("W-21 invalid weekday rejected", bad_week.get("ok") is False and bad_week.get("code") == "invalid-weekday", bad_week)
        bad_interval = call("POST", "/workflow/schedule", {"name": wf_name, "schedule": {"kind": "everyMinutes", "everyMinutes": 4}})
        ok("W-21 interval out of range rejected", bad_interval.get("ok") is False and bad_interval.get("code") == "interval-out-of-range", bad_interval)
        fut = (datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(days=2)).strftime("%Y-%m-%dT%H:%M:%SZ")
        s3 = call("POST", "/workflow/schedule", {"name": wf_name, "schedule": {"kind": "once", "at": fut}})
        ok("W-21 one-time future accepted", s3.get("ok") is True and (s3.get("schedule") or {}).get("kind") == "once", s3)
        rows3 = call("GET", "/workflow/schedules").get("schedules") or []
        r3 = next((r for r in rows3 if r.get("workflowID") == wf_id), None)
        ok("W-21 one-time still keeps trigger", r3 is not None and r3.get("hasTrigger") is True, r3)
        legacy = call("POST", "/workflow/schedule", {"name": wf_name, "everyMinutes": "5"})
        ok("W-21 legacy everyMinutes still accepted", legacy.get("ok") is True, legacy)
    finally:
        if wf_name:
            call("POST", "/workflow/unschedule", {"name": wf_name})
        if wf_id:
            call("POST", "/workflow/delete", {"id": wf_id})
        if wf_name:
            call("POST", "/workflow/runs/clear", {"name": wf_name})
        server.shutdown(); server.server_close()


def run_v21(work):
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        print("skip: ffmpeg unavailable for V-21"); return
    src = pathlib.Path(work) / "batch-src.mp4"
    subprocess.run([ffmpeg, "-y", "-f", "lavfi", "-i", "color=c=red:s=64x64:d=1",
                    "-c:v", "libx264", "-pix_fmt", "yuv420p", str(src)],
                   capture_output=True, timeout=60)
    if not src.is_file():
        ok("V-21 video fixture", False); return
    def vedit(body): return call("POST", "/video/edit", body)
    try:
        call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        ready = wait_until(lambda: vedit({"action": "state"}),
                           lambda s: s.get("ok") is True, timeout=25)
        ok("V-21 VideoPro editor open", bool(ready and ready.get("ok")), ready)
        if not ready or not ready.get("ok"):
            return
        vedit({"action": "new"})
        added = []
        for i in range(3):
            a = vedit({"action": "addclip", "path": str(src), "track": "video",
                       "at": i, "duration": 0.8})
            added.append(a)
        text_added = vedit({"action": "addtext", "text": "V21", "at": 0, "duration": 1})
        ok("V-21 video/text clips added", all(a.get("ok") for a in added) and text_added.get("ok") is True,
           [added, text_added])
        st = vedit({"action": "state"})
        clips = st.get("clips") or []
        video_ids = [c.get("id") for c in clips if c.get("label") == "batch-src.mp4" or c.get("source") == str(src)]
        if len(video_ids) < 3:
            video_ids = [c.get("id") for c in clips if c.get("kind") != "text" and c.get("id")][:3]
        text_ids = [c.get("id") for c in clips if c.get("text") or c.get("kind") == "text"]
        ok("V-21 fixture clip ids", len(video_ids) >= 3 and len(text_ids) >= 1, clips)
        if len(video_ids) < 3 or not text_ids:
            return
        g = vedit({"action": "color", "op": "set", "id": video_ids[0], "exposure": 0.4, "warmth": 0.2})
        saved = vedit({"action": "colorlook", "op": "save", "name": "V21 Batch Look", "clip": video_ids[0]})
        look_id = (saved.get("look") or {}).get("id")
        ok("V-21 look fixture saved", g.get("ok") is True and saved.get("ok") is True and bool(look_id), saved)
        if not look_id:
            return
        batch = call("POST", "/video/color-look/apply-batch",
                     {"lookID": look_id, "clipIDs": [video_ids[1], video_ids[2], text_ids[0]]})
        ok("V-21 batch applies video/skips text", batch.get("ok") is True and batch.get("applied") == 2
           and batch.get("unchanged") == 0 and batch.get("skipped") == 1 and batch.get("changed") == 2, batch)
        st2 = vedit({"action": "state"})
        row = {c.get("id"): c for c in st2.get("clips") or []}
        cb = (row.get(video_ids[1], {}).get("color") or {})
        ok("V-21 batch grade visible", abs(cb.get("exposure", 0) - 0.4) < 1e-6
           and abs(cb.get("warmth", 0) - 0.2) < 1e-6, cb)
        undone = vedit({"action": "undo"})
        st3 = vedit({"action": "state"})
        row3 = {c.get("id"): c for c in st3.get("clips") or []}
        ok("V-21 one undo restores batch", undone.get("ok") is True
           and not (row3.get(video_ids[1], {}).get("color") or {}).get("exposure"), row3.get(video_ids[1]))
        again = call("POST", "/video/color-look/apply-batch",
                     {"lookID": look_id, "clipIDs": [video_ids[0], video_ids[1], video_ids[2], text_ids[0]]})
        ok("V-21 unchanged classified", again.get("ok") is True and again.get("applied") == 2
           and again.get("unchanged") == 1 and again.get("skipped") == 1, again)
        same = call("POST", "/video/color-look/apply-batch",
                    {"lookID": look_id, "clipIDs": [video_ids[1], video_ids[2]]})
        ok("V-21 repeat changed=0", same.get("ok") is True and same.get("changed") == 0
           and same.get("unchanged") == 2, same)
        missing = call("POST", "/video/color-look/apply-batch",
                       {"lookID": look_id, "clipIDs": [video_ids[1], str(uuid.uuid4())]})
        ok("V-21 missing clip rejected", missing.get("ok") is False and missing.get("code") == "clip-not-found", missing)
        no_target = call("POST", "/video/color-look/apply-batch", {"lookID": look_id, "clipIDs": []})
        ok("V-21 empty targets rejected", no_target.get("ok") is False and no_target.get("code") == "no-targets", no_target)
        only_text = call("POST", "/video/color-look/apply-batch", {"lookID": look_id, "clipIDs": [text_ids[0]]})
        ok("V-21 no visual targets rejected", only_text.get("ok") is False
           and only_text.get("code") == "no-eligible-targets", only_text)
    finally:
        try:
            vedit({"action": "new"})
        except Exception:
            pass
        try: src.unlink(missing_ok=True)
        except Exception: pass


def run_i20(work, data_dir):
    png = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")
    logo = pathlib.Path(work) / "logo.png"
    logo.write_bytes(png)
    tag = uuid.uuid4().hex[:6]
    text_name = f"V0949 Text {tag}"
    logo_name = f"V0949 Logo {tag}"
    parent = pathlib.Path(work) / "pack-parent"; parent.mkdir(exist_ok=True)
    def preset_ids():
        rows = call("POST", "/diag/image-batch-watermark/preset", {"action": "list"}).get("presets") or []
        return {r.get("name"): r.get("id") for r in rows}
    def cleanup_presets():
        ids = preset_ids()
        for name in (text_name, logo_name, text_name + " (Imported)", logo_name + " (Imported)"):
            if name in ids:
                call("POST", "/diag/image-batch-watermark/preset", {"action": "remove", "id": ids[name]})
    try:
        cleanup_presets()
        s1 = call("POST", "/diag/image-batch-watermark/preset",
                  {"action": "save", "name": text_name,
                   "params": {"kind": "text", "text": "© V0949", "opacity": 0.7, "scale": 0.05}})
        s2 = call("POST", "/diag/image-batch-watermark/preset",
                  {"action": "save", "name": logo_name,
                   "params": {"kind": "image", "imagePath": str(logo), "opacity": 0.5, "scale": 0.06}})
        ok("I-20 text/image presets saved", s1.get("ok") is True and s2.get("ok") is True, (s1, s2))
        exported = call("POST", "/image/batch-watermark/presets/export", {"parent": str(parent)})
        pack = pathlib.Path(str(exported.get("path") or ""))
        ok("I-20 export directory pack", exported.get("ok") is True and pack.is_dir()
           and exported.get("presetCount") == 2 and exported.get("assetCount") == 1
           and len(str(exported.get("contentHash") or "")) == 64, exported)
        if not pack.is_dir():
            return
        manifest = json.loads((pack / "manifest.json").read_text(encoding="utf-8"))
        presets = json.loads((pack / "presets.json").read_text(encoding="utf-8"))
        presets_raw = (pack / "presets.json").read_text(encoding="utf-8")
        asset_files = list((pack / "images").glob("*"))
        ok("I-20 pack structure/no absolute path",
           manifest.get("schema") == "desire-image-watermark-presets/1"
           and len(presets) == 2 and len(manifest.get("imageAssets") or []) == 1
           and len(asset_files) == 1 and str(work) not in presets_raw
           and "imagePath" not in presets_raw
           and asset_files[0].name == manifest["imageAssets"][0]["sha256"] + ".png"
           and sha_bytes(asset_files[0].read_bytes()) == manifest["imageAssets"][0]["sha256"], (manifest, presets))
        # conflict policies against existing presets
        pv_rename = call("POST", "/image/batch-watermark/presets/preview",
                         {"packURL": str(pack), "policy": "rename"})
        ok("I-20 preview rename plan", pv_rename.get("ok") is True
           and (pv_rename.get("counts") or {}).get("rename") == 2
           and pv_rename.get("resultingCount") == 4
           and pv_rename.get("requiresConfirmReplace") is False, pv_rename)
        pv_replace = call("POST", "/image/batch-watermark/presets/preview",
                          {"packURL": str(pack), "policy": "replace"})
        ok("I-20 preview replace requires confirm", pv_replace.get("ok") is True
           and (pv_replace.get("counts") or {}).get("replace") == 2
           and pv_replace.get("requiresConfirmReplace") is True, pv_replace)
        before_ids = preset_ids()
        need_confirm = call("POST", "/image/batch-watermark/presets/apply",
                            {"planID": pv_replace.get("planID"), "planHash": pv_replace.get("planHash")})
        ok("I-20 replace without confirm rejected", need_confirm.get("ok") is False
           and need_confirm.get("code") == "confirm-required", need_confirm)
        replaced = call("POST", "/image/batch-watermark/presets/apply",
                        {"planID": pv_replace.get("planID"), "planHash": pv_replace.get("planHash"),
                         "confirmReplace": True})
        after_ids = preset_ids()
        ok("I-20 replace apply + id preserved", replaced.get("ok") is True
           and replaced.get("replaced") == 2 and replaced.get("undoAvailable") is True
           and after_ids.get(text_name) == before_ids.get(text_name)
           and after_ids.get(logo_name) == before_ids.get(logo_name), (replaced, before_ids, after_ids))
        undo = call("POST", "/image/batch-watermark/presets/undo", {})
        ok("I-20 undo restores presets", undo.get("ok") is True and undo.get("restoredCount") == 2, undo)
        undo2 = call("POST", "/image/batch-watermark/presets/undo", {})
        ok("I-20 second undo no-undo", undo2.get("ok") is False and undo2.get("code") == "no-undo", undo2)
        # apply to empty store from exported pack → managed asset + persisted across read
        cleanup_presets()
        pv_add = call("POST", "/image/batch-watermark/presets/preview",
                      {"packURL": str(pack), "policy": "rename"})
        applied = call("POST", "/image/batch-watermark/presets/apply",
                       {"planID": pv_add.get("planID"), "planHash": pv_add.get("planHash")})
        ok("I-20 apply into empty store", applied.get("ok") is True and applied.get("added") == 2
           and applied.get("presetCount") == 2, applied)
        assets_dir = pathlib.Path(data_dir) / "ImageWatermarkPresets" / "assets"
        managed = list(assets_dir.glob("*.png")) if assets_dir.is_dir() else []
        ok("I-20 managed asset written", len(managed) >= 1 and managed[0].is_file()
           and sha_bytes(managed[0].read_bytes()) == manifest["imageAssets"][0]["sha256"], managed)
        # tampered pack rejected
        bad_pack = pathlib.Path(work) / "tampered-pack"
        shutil.copytree(pack, bad_pack)
        for f in (bad_pack / "images").glob("*"):
            f.write_bytes(b"tampered")
        bad_preview = call("POST", "/image/batch-watermark/presets/preview",
                           {"packURL": str(bad_pack), "policy": "rename"})
        ok("I-20 tampered asset rejected", bad_preview.get("ok") is False
           and bad_preview.get("code") == "image-asset-mismatch", bad_preview)
        bad_dir = call("POST", "/image/batch-watermark/presets/preview",
                       {"packURL": str(pathlib.Path(work) / "missing-pack"), "policy": "rename"})
        ok("I-20 missing pack rejected", bad_dir.get("ok") is False and bad_dir.get("code") == "invalid-input", bad_dir)
        call("POST", "/image/batch-watermark/presets/undo", {})
    finally:
        cleanup_presets()


def make_xlsx(path, states=None):
    states = states or {}
    def sheet_tag(i, name):
        st = states.get(i)
        s = f' state="{st}"' if st else ''
        return f'<sheet name="{name}" sheetId="{i}" r:id="rId{i}"{s}/>'
    workbook = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
                'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
                '<sheets>' + ''.join(sheet_tag(i, n) for i, n in enumerate(["A", "B", "C", "D"], 1)) +
                '</sheets></workbook>')
    rels = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' +
            ''.join(f'<Relationship Id="rId{i}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet{i}.xml"/>' for i in range(1, 5)) +
            '</Relationships>')
    types = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
             '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
             '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>' +
             ''.join(f'<Override PartName="/xl/worksheets/sheet{i}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' for i in range(1, 5)) +
             '</Types>')
    def cell_sheet(text):
        return ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
                f'<sheetData><row r="1"><c r="A1" t="inlineStr"><is><t>{text}</t></is></c></row></sheetData></worksheet>')
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", types)
        z.writestr("_rels/.rels", '<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>')
        z.writestr("xl/workbook.xml", workbook)
        z.writestr("xl/_rels/workbook.xml.rels", rels)
        for i, name in enumerate(["alpha", "beta", "gamma", "delta"], 1):
            z.writestr(f"xl/worksheets/sheet{i}.xml", cell_sheet(name))


def run_o22(work):
    xlsx = pathlib.Path(work) / "visibility.xlsx"
    make_xlsx(xlsx, {2: "hidden", 3: "veryHidden"})
    try:
        sheets = call("GET", "/spreadsheet/sheets?path=" + urllib.parse.quote(str(xlsx)))
        vis = [(s.get("name"), s.get("visibility"), s.get("visible")) for s in sheets.get("sheets") or []]
        ok("O-22 sheets expose visibility", sheets.get("ok") is True and vis ==
           [("A", "visible", True), ("B", "hidden", False), ("C", "veryHidden", False), ("D", "visible", True)], vis)
        h1 = call("POST", "/documents/spreadsheet/sheet-op", {"path": str(xlsx), "op": "hide", "sheet": 1})
        ok("O-22 hide sheet", h1.get("ok") is True
           and (h1.get("sheets") or [])[0].get("visibility") == "hidden", h1)
        hlast = call("POST", "/documents/spreadsheet/sheet-op", {"path": str(xlsx), "op": "hide", "sheet": 4})
        ok("O-22 hide last visible rejected", hlast.get("ok") is False
           and hlast.get("code") == "last-visible-sheet", hlast)
        dlast = call("POST", "/documents/spreadsheet/sheet-op", {"path": str(xlsx), "op": "delete", "sheet": 4, "confirm": True})
        ok("O-22 delete last visible rejected", dlast.get("ok") is False
           and dlast.get("code") == "last-visible-sheet", dlast)
        hdup = call("POST", "/documents/spreadsheet/sheet-op", {"path": str(xlsx), "op": "hide", "sheet": 2})
        ok("O-22 hide already hidden rejected", hdup.get("ok") is False
           and hdup.get("code") == "sheet-not-visible", hdup)
        s2 = call("POST", "/documents/spreadsheet/sheet-op", {"path": str(xlsx), "op": "show", "sheet": 2})
        ok("O-22 unhide hidden", s2.get("ok") is True
           and (s2.get("sheets") or [])[1].get("visibility") == "visible", s2)
        s2again = call("POST", "/documents/spreadsheet/sheet-op", {"path": str(xlsx), "op": "show", "sheet": 2})
        ok("O-22 show visible rejected", s2again.get("ok") is False
           and s2again.get("code") == "sheet-not-hidden", s2again)
        del_d = call("POST", "/documents/spreadsheet/sheet-op", {"path": str(xlsx), "op": "delete", "sheet": 4, "confirm": True})
        ok("O-22 delete visible while another visible remains", del_d.get("ok") is True
           and [(s.get("name"), s.get("visibility")) for s in del_d.get("sheets") or []] ==
           [("A", "hidden"), ("B", "visible"), ("C", "veryHidden")], del_d)
        dup_b = call("POST", "/documents/spreadsheet/sheet-op", {"path": str(xlsx), "op": "duplicate", "sheet": 2})
        dup_row = next((s for s in dup_b.get("sheets") or [] if s.get("name", "").startswith("B")), {})
        ok("O-22 duplicate visible", dup_b.get("ok") is True and dup_row.get("visibility") == "visible", dup_b)
        rn_a = call("POST", "/documents/spreadsheet/sheet-op", {"path": str(xlsx), "op": "rename", "sheet": 1, "name": "AlphaHidden"})
        ok("O-22 rename preserves hidden state", rn_a.get("ok") is True
           and (rn_a.get("sheets") or [])[0].get("visibility") == "hidden", rn_a)
        with zipfile.ZipFile(xlsx) as z:
            wb = z.read("xl/workbook.xml").decode()
        ok("O-22 workbook XML state persisted", 'name="AlphaHidden"' in wb and 'state="hidden"' in wb
           and 'state="veryHidden"' in wb, wb)
        bad = pathlib.Path(work) / "badstate.xlsx"
        make_xlsx(bad, {2: "bogus"})
        br = call("GET", "/spreadsheet/sheets?path=" + urllib.parse.quote(str(bad)))
        ok("O-22 unknown sheet state rejected", br.get("ok") is False
           and br.get("code") == "malformed-workbook", br)
    finally:
        try: xlsx.unlink(missing_ok=True)
        except Exception: pass


def run_p21():
    today = datetime.date.today().isoformat()
    title = f"V0949 Reminder {uuid.uuid4().hex[:6]}"
    post_id = None
    try:
        post = call("POST", "/promotion/post",
                    {"platform": "X", "title": title, "body": "reminder fixture",
                     "status": "draft", "plannedFor": today})
        post_id = (post.get("post") or {}).get("id") or post.get("id")
        ok("P-21 draft fixture created", post.get("ok") is True or bool(post_id), post)
        st0 = call("GET", "/promotion/reminders")
        ok("P-21 state readable", st0.get("ok") is True
           and (st0.get("config") or {}).get("enabled") is False
           and st0.get("todayDue", 0) >= 1, st0)
        bad = call("POST", "/promotion/reminders", {"enabled": True, "hour": 24, "minute": 0})
        ok("P-21 invalid time rejected", bad.get("ok") is False and bad.get("code") == "invalid-time", bad)
        saved = call("POST", "/promotion/reminders", {"enabled": True, "hour": 0, "minute": 0})
        ok("P-21 config saved", saved.get("ok") is True
           and (saved.get("config") or {}).get("enabled") is True, saved)
        hist_before = call("GET", "/notifications/history?limit=200")
        n_before = len([e for e in (hist_before.get("records") or []) if e.get("source") == "promotion"])
        run = call("POST", "/promotion/reminders", {"enabled": True, "hour": 0, "minute": 0, "runNow": True})
        ok("P-21 reminder runs once", run.get("ok") is True and run.get("runOutcome") == "notified", run)
        state1 = run.get("state") or {}
        ok("P-21 state records day", state1.get("lastDeliveredDay") == today
           and state1.get("lastEvaluatedDay") == today
           and state1.get("lastOutcome") in ("delivered", "held"), state1)
        hist = call("GET", "/notifications/history?limit=200")
        entries = [e for e in (hist.get("records") or []) if e.get("source") == "promotion"]
        ok("P-21 notification history source", len(entries) == n_before + 1, (n_before, entries))
        again = call("POST", "/promotion/reminders", {"runNow": True})
        ok("P-21 same day dedup", again.get("ok") is True
           and again.get("runOutcome") == "already-evaluated", again)
        hist2 = call("GET", "/notifications/history?limit=200")
        entries2 = [e for e in (hist2.get("records") or []) if e.get("source") == "promotion"]
        ok("P-21 no duplicate notification", len(entries2) == len(entries), len(entries2))
        tomorrow = datetime.datetime.combine(datetime.date.today() + datetime.timedelta(days=1),
                                             datetime.time(10, 0)).timestamp()
        ev = call("POST", "/diag/promotion-reminder/evaluate", {"now": tomorrow, "force": True})
        ok("P-21 next day evaluates again", ev.get("ok") is True
           and ev.get("runOutcome") == "notified"
           and (ev.get("state") or {}).get("lastDeliveredDay") ==
           (datetime.date.today() + datetime.timedelta(days=1)).isoformat(), ev)
        routed = call("POST", "/notifications/action",
                      {"category": "PROMOTION_REMINDER",
                       "identifier": f"desire.promotion.reminder.{today}",
                       "userInfo": {"deepLink": "promotion.calendar"}})
        ok("P-21 notification action route ok", routed.get("ok") is True, routed)
        empty = call("POST", "/promotion/reminders", {"enabled": False})
        ok("P-21 disable config", empty.get("ok") is True
           and (empty.get("config") or {}).get("enabled") is False, empty)
    finally:
        call("POST", "/promotion/reminders", {"enabled": False})
        if post_id:
            # best-effort cleanup: remove via workbench if a delete route exists; isolated data only otherwise
            for path in ("/promotion/post/remove", "/promotion/post"):
                try:
                    r = call("POST", path, {"id": post_id, "remove": True})
                    if r.get("ok") is True:
                        break
                except Exception:
                    pass


def main():
    global ONLY
    ONLY = [a for a in sys.argv[1:] if not a.startswith("-")]
    if "--only" in sys.argv:
        i = sys.argv.index("--only")
        ONLY = [sys.argv[i + 1]] if i + 1 < len(sys.argv) else []
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    data_dir = startup.get("dataDir")
    if startup.get("prefs") != "isolated" or not data_dir:
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-v0949-"))
    areas = {
        "bookmark-health-report": lambda: run_b22(work),
        "agent-draft-center": lambda: run_a20(),
        "dpp-adapter-update-prefs": lambda: run_f20(work),
        "workflow-schedule-recurrence": lambda: run_w21(work),
        "video-color-look-batch": lambda: run_v21(work),
        "image-watermark-preset-pack": lambda: run_i20(work, data_dir),
        "xlsx-sheet-visibility": lambda: run_o22(work),
        "promotion-calendar-reminders": lambda: run_p21(),
    }
    try:
        for name, fn in areas.items():
            if ONLY and name not in ONLY:
                continue
            fn()
    finally:
        shutil.rmtree(work, ignore_errors=True)
    failed = [label for label, passed in checks if not passed]
    print(f"\nv0.9.49 E2E ({','.join(ONLY) or 'all'}): {len(checks)-len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
