#!/usr/bin/env python3
"""v0.9.51 八项定向 E2E（封闭实例 + 桥；不占前台/不联网真实服务）。

用法：python3 tests/v0951-e2e.py --only <area>
areas: webapp-pack / agent-sidebar-search / agent-task-pages / schedule-dst-report /
       video-look-library-pack / image-watermark-overrides / xlsx-sheet-protection /
       promotion-calendar-ics-import
"""
import json
import http.server
import os
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
import uuid
import zipfile
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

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


def wait_until(fn, pred, timeout=25, interval=0.25):
    end = time.time() + timeout
    value = None
    while time.time() < end:
        value = fn()
        if pred(value):
            return value
        time.sleep(interval)
    return value


def import_conversation(title, messages):
    payload = {"format": "desire-conversation/1", "exportedAt": int(time.time()),
               "title": title, "model": "fake-v0951", "messages": messages}
    return call("POST", "/agent/conversations/import",
                {"json": json.dumps(payload, ensure_ascii=False)})


class _HelloHandler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        body = (b"<!doctype html><html><head><title>V0951 Fixture</title></head>"
                b"<body><button id='ok'>OK</button></body></html>")
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def make_png1():
    sig = b"\x89PNG\r\n\x1a\n"
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    ihdr = struct.pack(">IIBBBBB", 1, 1, 8, 6, 0, 0, 0)
    raw = b"\x00\xff\x00\x00\xff"
    return sig + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b"")


# ---------------------------------------------------------------------------
# B-24 Web Apps configuration pack
# ---------------------------------------------------------------------------

def area_webapp_pack():
    tag = uuid.uuid4().hex[:6]
    work = pathlib.Path(tempfile.mkdtemp(prefix="v0951-webapps-"))
    export = work / f"config-{tag}.desirewebapps"
    ids = []
    try:
        call("POST", "/diag/webapp-pack/reset", {})
        a = call("POST", "/webapps/add", {"url": f"https://docs-{tag}.example.com/app",
                                          "name": f"Docs {tag}", "shareSession": False})
        b = call("POST", "/webapps/add", {"url": f"https://mail-{tag}.example.com",
                                          "name": f"Mail {tag}", "shareSession": True})
        ids = [x.get("id") for x in (a.get("app"), b.get("app")) if x and x.get("id")]
        ok("B-24 add web apps", a.get("ok") is True and b.get("ok") is True and len(ids) == 2, [a, b])
        if len(ids) != 2:
            return
        ex = call("POST", "/webapps/pack/export", {"path": str(export)})
        ok("B-24 export pack", ex.get("ok") is True and ex.get("count", 0) >= 2
           and export.exists() and ex.get("sha256"), ex)
        raw = json.loads(export.read_text())
        text = export.read_text()
        ok("B-24 pack field whitelist",
           raw.get("schema") == "desire-webapps-pack/1"
           and "cookie" not in text.lower() and "launcherPath" not in text
           and "iconPath" not in text and "lastURL" not in text
           and all("shareSession" in e for e in raw.get("apps", [])), raw)
        ex2 = call("POST", "/webapps/pack/export", {"path": str(export)})
        ok("B-24 export refuses overwrite", ex2.get("ok") is False and ex2.get("code") == "file-exists", ex2)
        bad = call("POST", "/webapps/pack/preview", {"path": str(work / "x.txt")})
        ok("B-24 preview bad path", bad.get("ok") is False and bad.get("code") == "path-invalid", bad)
        for i in ids:
            call("POST", "/webapps/delete", {"id": i})
        ids = []
        prev = call("POST", "/webapps/pack/preview", {"path": str(export)})
        ok("B-24 preview after delete shows new",
           prev.get("ok") is True and prev.get("counts", {}).get("new", 0) >= 2
           and any(e.get("status") == "new" for e in prev.get("entries", [])), prev)
        plan_id = prev.get("planID")
        no_confirm = call("POST", "/webapps/pack/apply", {"planID": plan_id})
        ok("B-24 apply requires confirm", no_confirm.get("ok") is False
           and no_confirm.get("code") == "confirm-required", no_confirm)
        applied = call("POST", "/webapps/pack/apply", {
            "planID": plan_id, "confirm": True, "expectedPackHash": prev.get("packHash")})
        ok("B-24 apply restores apps", applied.get("ok") is True and applied.get("added", 0) >= 2
           and applied.get("undoAvailable") is True, applied)
        listed = call("GET", "/webapps")
        names = {x.get("name") for x in (listed.get("apps") or [])}
        ok("B-24 apps visible after apply", f"Docs {tag}" in names and f"Mail {tag}" in names, listed)
        stale = call("POST", "/webapps/pack/apply", {"planID": plan_id, "confirm": True})
        ok("B-24 plan is single-use/stale", stale.get("ok") is False
           and stale.get("code") in ("plan-not-found", "stale-plan"), stale)
        undone = call("POST", "/webapps/pack/undo", {})
        ok("B-24 undo restores snapshot", undone.get("ok") is True, undone)
        names2 = {x.get("name") for x in (call("GET", "/webapps").get("apps") or [])}
        ok("B-24 undo removed imported apps", f"Docs {tag}" not in names2 and f"Mail {tag}" not in names2, names2)
    finally:
        for i in ids:
            try:
                call("POST", "/webapps/delete", {"id": i})
            except Exception:
                pass
        call("POST", "/diag/webapp-pack/reset", {})
        shutil.rmtree(work, ignore_errors=True)


# ---------------------------------------------------------------------------
# A-22 sidebar full-text search
# ---------------------------------------------------------------------------

def area_agent_sidebar_search():
    tag = uuid.uuid4().hex[:6]
    kw = f"NEEDLE{tag}"
    title_kw = f"TITLE{tag}"
    created = []
    try:
        conv1 = import_conversation(f"Search fixture {tag}", [
            {"id": str(uuid.uuid4()), "role": "user", "content": f"first message with {kw} inside", "createdAt": int(time.time())},
            {"id": str(uuid.uuid4()), "role": "assistant", "content": "unrelated reply", "createdAt": int(time.time()) + 1},
        ])
        c1 = conv1.get("id") or conv1.get("conversationID")
        conv2 = import_conversation(f"{title_kw} notes", [
            {"id": str(uuid.uuid4()), "role": "user", "content": "nothing matching here", "createdAt": int(time.time())},
        ])
        c2 = conv2.get("id") or conv2.get("conversationID")
        created = [x for x in (c1, c2) if x]
        ok("A-22 conversation fixtures", len(created) == 2, [conv1, conv2])
        if len(created) != 2:
            return
        res = call("GET", f"/conversations/search/hits?q={kw}&limit=20")
        hit_conv = next((r for r in (res.get("results") or []) if r.get("conversationID") == c1), None)
        ok("A-22 message-level hit returned",
           res.get("ok") is True and res.get("totalMatches", 0) >= 1 and hit_conv
           and hit_conv.get("messageHitCount", 0) >= 1
           and hit_conv.get("hits") and hit_conv["hits"][0].get("messageID")
           and kw.lower() in (hit_conv["hits"][0].get("snippet") or "").lower()
           and hit_conv["hits"][0].get("matchKind") == "message", res)
        hit = (hit_conv or {}).get("hits", [{}])[0]
        loc = hit.get("matchRangeLocation")
        length = hit.get("matchRangeLength")
        snip = hit.get("snippet") or ""
        ok("A-22 snippet range points at query",
           isinstance(loc, int) and isinstance(length, int)
           and snip[loc:loc + length].lower() == kw.lower(), hit)
        res_title = call("GET", f"/conversations/search/hits?q={title_kw}")
        ok("A-22 title hit", res_title.get("ok") is True
           and any(r.get("conversationID") == c2 and r.get("titleHit") is True
                   for r in (res_title.get("results") or [])), res_title)
        short = call("GET", "/conversations/search/hits?q=a")
        ok("A-22 short query rejected", short.get("ok") is False and short.get("code") == "query-too-short", short)
        old = call("GET", f"/conversations/search?q={kw}&limit=5")
        ok("A-22 existing search endpoint unchanged",
           "results" not in old and isinstance(old.get("hits"), list) and old.get("count", 0) >= 1
           and old["hits"] and old["hits"][0].get("id") == c1
           and "snippet" in old["hits"][0] and "matchedIn" in old["hits"][0], old)
    finally:
        if created:
            call("POST", "/conversations/delete", {"ids": created})


# ---------------------------------------------------------------------------
# F-21 task page ownership / handback / finish
# ---------------------------------------------------------------------------

def area_agent_task_pages():
    tag = uuid.uuid4().hex[:6]
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), _HelloHandler)
    port = server.server_address[1]
    threading.Thread(target=server.serve_forever, daemon=True).start()
    user_url = f"http://127.0.0.1:{port}/user-{tag}"
    agent_url = f"http://127.0.0.1:{port}/agent-{tag}"
    conv = import_conversation(f"Task page fixture {tag}", [
        {"id": str(uuid.uuid4()), "role": "user", "content": "open tabs", "createdAt": int(time.time())},
    ])
    cid = conv.get("id") or conv.get("conversationID")
    try:
        ok("F-21 conversation fixture", bool(cid), conv)
        if not cid:
            return
        # Bridge-created user tab must never be closed by Agent finish.
        user_tab = call("POST", "/new-tab", {"url": user_url})
        ok("F-21 user tab created", user_tab.get("ok") is True or "index" in str(user_tab), user_tab)
        state_before = call("GET", "/state")
        n_before = sum(len(w.get("tabs") or []) for w in (state_before.get("windows") or []))
        direct = call("POST", "/diag/tool-direct", {"tool": "newTab",
                                                    "args": {"url": agent_url}})
        ok("F-21 agent opens tab via tool", direct.get("ok") is True
           and not str(direct.get("result") or "").startswith("Error:"), direct)
        wait_until(lambda: call("GET", "/state"),
                   lambda st: any(f"/agent-{tag}" in str(t.get("url", ""))
                                  for t in (st.get("tabs") or [])),
                   timeout=10)
        time.sleep(0.8)
        snap = wait_until(lambda: call("GET", f"/agent/task-pages?conversationId={cid}"),
                          lambda s: s.get("ok") is True and (s.get("counts") or {}).get("agentOpened", 0) >= 1,
                          timeout=10)
        entries = snap.get("entries") or []
        agent_entry = next((e for e in entries if e.get("openedByAgent") is True and e.get("state") == "active"), None)
        ok("F-21 ledger records agent-opened tab", snap.get("ok") is True and agent_entry is not None
           and agent_entry.get("owner") == "agent", snap)
        if not agent_entry:
            return
        tab_id = agent_entry.get("tabID")
        take = call("POST", "/agent/task-pages/takeover", {"conversationId": cid, "tabID": tab_id})
        ok("F-21 takeover", take.get("ok") is True
           and any(e.get("tabID") == tab_id and e.get("state") == "userTakeover" for e in take.get("entries") or []), take)
        blocked = call("POST", "/diag/tool-direct", {"tool": "getPageSnapshot", "args": {"refresh": True}})
        ok("F-21 mutating/read tool blocked during takeover",
           "page-taken-over" in str(blocked.get("result") or ""), blocked)
        hb = call("POST", "/agent/task-pages/handback", {"conversationId": cid, "tabID": tab_id})
        ok("F-21 handback requires re-observation",
           hb.get("ok") is True and any(e.get("tabID") == tab_id and e.get("needsReobserve") is True
                                         for e in hb.get("entries") or []), hb)
        hb2 = call("POST", "/agent/task-pages/handback", {"conversationId": cid, "tabID": tab_id})
        ok("F-21 handback invalid-state", hb2.get("ok") is False and hb2.get("code") == "invalid-state", hb2)
        kept = call("POST", "/agent/task-pages/keep", {"conversationId": cid, "tabID": tab_id, "keep": True})
        ok("F-21 keep toggle", kept.get("ok") is True
           and any(e.get("tabID") == tab_id and e.get("keepOnFinish") is True for e in kept.get("entries") or []), kept)
        call("POST", "/agent/task-pages/keep", {"conversationId": cid, "tabID": tab_id, "keep": False})
        obs = wait_until(lambda: call("POST", "/diag/tool-direct", {"tool": "getPageSnapshot", "args": {"refresh": True}}),
                         lambda r: r.get("ok") is True and not str(r.get("result") or "").startswith("Error:"),
                         timeout=8)
        ok("F-21 snapshot succeeds after handback", obs.get("ok") is True
           and not str(obs.get("result") or "").startswith("Error:"), obs)
        call("POST", "/agent/task-pages/keep", {"conversationId": cid, "tabID": tab_id, "keep": False})
        # Re-observe should have cleared needsReobserve; ensure via snapshot.
        snap2 = call("GET", f"/agent/task-pages?conversationId={cid}")
        cleared = next((e for e in snap2.get("entries") or [] if e.get("tabID") == tab_id), {})
        ok("F-21 re-observation clears flag", cleared.get("needsReobserve") is False, cleared)
        dry = call("POST", "/agent/task-pages/finish", {"conversationId": cid})
        ok("F-21 finish dry-run plan", dry.get("ok") is True and dry.get("dryRun") is True
           and dry.get("planID") and dry.get("closeCount", 0) >= 1
           and any(i.get("tabID") == tab_id and i.get("action") == "close" for i in dry.get("items") or []), dry)
        plan_id = dry.get("planID")
        conf = call("POST", "/agent/task-pages/finish", {
            "conversationId": cid, "planID": plan_id, "confirm": True, "keep": []})
        ok("F-21 finish closes only agent page", conf.get("ok") is True
           and tab_id in (conf.get("closed") or []), conf)
        state_after = call("GET", "/state")
        tabs_after = state_after.get("tabs") or []
        ok("F-21 user tab remains open", any(f"/user-{tag}" in str(t.get("url", "")) for t in tabs_after)
           and not any(f"/agent-{tag}" in str(t.get("url", "")) for t in tabs_after), tabs_after)
        again = call("POST", "/agent/task-pages/finish", {
            "conversationId": cid, "planID": plan_id, "confirm": True, "keep": []})
        ok("F-21 finish plan is single-use", again.get("ok") is False
           and again.get("code") in ("plan-not-found", "finish-stale-plan"), again)
        _ = n_before
    finally:
        if cid:
            call("POST", "/conversations/delete", {"id": cid})
        # Close the fixture user tab via bridge by matching URL.
        st = call("GET", "/state")
        for i, t in enumerate(st.get("tabs") or []):
            if f"/user-{tag}" in str(t.get("url", "")):
                call("POST", "/close-tab", {"index": i})
        call("POST", "/diag/webapp-pack/reset", {})
        server.shutdown()
        server.server_close()


# ---------------------------------------------------------------------------
# W-23 DST report
# ---------------------------------------------------------------------------

def area_schedule_dst_report():
    tag = uuid.uuid4().hex[:6]
    names = [f"v0951-dst-{tag}-ny", f"v0951-dst-{tag}-sh", f"v0951-dst-{tag}-interval"]
    try:
        c1 = call("POST", "/agent/tasks/create", {"name": names[0], "prompt": "probe",
                                                  "hour": 2, "minute": 30, "timeZone": "America/New_York"})
        c2 = call("POST", "/agent/tasks/create", {"name": names[1], "prompt": "probe",
                                                  "hour": 9, "minute": 0, "timeZone": "Asia/Shanghai"})
        c3 = call("POST", "/agent/tasks/create", {"name": names[2], "prompt": "probe",
                                                  "minutes": 30, "timeZone": "America/New_York"})
        ok("W-23 create tasks", c1.get("ok") is not False and c2.get("ok") is not False
           and c3.get("ok") is not False, [c1, c2, c3])
        tasks = call("GET", "/agent/tasks").get("tasks") or []
        t1 = next((t for t in tasks if t.get("name") == names[0]), None)
        t2 = next((t for t in tasks if t.get("name") == names[1]), None)
        t3 = next((t for t in tasks if t.get("name") == names[2]), None)
        ok("W-23 tasks readable with timezone", bool(t1 and t2 and t3), tasks[:3])
        if not (t1 and t2 and t3):
            return
        bad = call("GET", "/agent/tasks/dst-report?days=401")
        ok("W-23 invalid days rejected", bad.get("ok") is False and bad.get("code") == "invalid-days", bad)
        missing = call("GET", f"/agent/tasks/dst-report?taskID={uuid.uuid4()}")
        ok("W-23 unknown task rejected", missing.get("ok") is False and missing.get("code") == "task-not-found", missing)
        rep = call("GET", "/agent/tasks/dst-report?days=400")
        ok("W-23 report lists all tasks", rep.get("ok") is True and len(rep.get("tasks") or []) >= 3
           and rep.get("windowDays") == 400, rep.get("tasks"))
        rows = {r.get("name"): r for r in (rep.get("tasks") or [])}
        ny = rows.get(names[0], {})
        ny_occ = ny.get("occurrences") or []
        risky = [o for o in ny_occ if o.get("classification") in ("gap-shifted", "ambiguous-first", "ambiguous-second")]
        ok("W-23 NY 02:30 risk classification", ny.get("riskLevel") in ("high", "low")
           and (ny.get("riskLevel") == "low" or len(risky) >= 1), ny)
        ok("W-23 Shanghai no DST", rows.get(names[1], {}).get("riskLevel") == "none"
           and rows.get(names[1], {}).get("transitions") == [], rows.get(names[1]))
        ok("W-23 interval unaffected", rows.get(names[2], {}).get("riskLevel") == "none"
           and all(o.get("classification") == "interval-unaffected"
                   for o in rows.get(names[2], {}).get("occurrences") or []), rows.get(names[2]))
        before = json.dumps(call("GET", "/agent/tasks").get("tasks") or [], sort_keys=True)
        _ = call("GET", f"/agent/tasks/dst-report?taskID={t1.get('id')}")
        after = json.dumps(call("GET", "/agent/tasks").get("tasks") or [], sort_keys=True)
        ok("W-23 report is read-only", before == after)
    finally:
        for n in names:
            call("POST", "/agent/tasks/remove", {"name": n})


# ---------------------------------------------------------------------------
# V-23 global Look library pack
# ---------------------------------------------------------------------------

def area_video_look_library_pack():
    tag = uuid.uuid4().hex[:6]
    work = pathlib.Path(tempfile.mkdtemp(prefix="v0951-looks-"))
    try:
        call("POST", "/diag/video-colorlook-library/reset", {})
        call("POST", "/diag/video-look-library-pack/reset", {})
        call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        ready = wait_until(lambda: call("POST", "/video/edit", {"action": "state"}),
                           lambda s: s.get("ok") is True, timeout=25)
        ok("V-23 VideoPro ready", (ready or {}).get("ok") is True, ready)
        if not (ready or {}).get("ok"):
            return
        call("POST", "/video/edit", {"action": "new"})
        call("POST", "/video/edit", {"action": "addtext", "text": "A", "at": 0, "duration": 2})
        st = call("POST", "/video/edit", {"action": "state"})
        clip = ((st.get("clips") or [{}])[0]).get("id")
        call("POST", "/video/edit", {"action": "color", "op": "set", "id": clip, "exposure": 0.5})
        name = f"PackLook {tag}"
        saved = call("POST", "/video/color-look-library/save", {"name": name, "clipID": clip})
        ok("V-23 seed global look", saved.get("ok") is True and saved.get("id"), saved)
        if not saved.get("id"):
            return
        ex = call("POST", "/video/look-library/pack/export", {"parent": str(work)})
        ok("V-23 export pack", ex.get("ok") is True and ex.get("lookCount") == 1
           and ex.get("lutCount") == 0 and pathlib.Path(ex.get("path", "")).is_dir(), ex)
        pack_path = ex.get("path", "")
        ok("V-23 pack layout", (pathlib.Path(pack_path) / "manifest.json").exists()
           and (pathlib.Path(pack_path) / "looks.json").exists(), pack_path)
        if not pack_path:
            return
        removed = call("POST", "/video/color-look-library/remove", {"id": saved.get("id")})
        ok("V-23 remove seed", removed.get("ok") is True, removed)
        prev = call("POST", "/video/look-library/pack/preview", {"packURL": pack_path})
        ok("V-23 preview new", prev.get("ok") is True and prev.get("counts", {}).get("new") == 1
           and prev.get("canApply") is True, prev)
        nc = call("POST", "/video/look-library/pack/apply", {"planID": prev.get("planID")})
        ok("V-23 apply requires confirm", nc.get("ok") is False and nc.get("code") == "confirm-required", nc)
        ap = call("POST", "/video/look-library/pack/apply", {
            "planID": prev.get("planID"), "confirm": True, "expectedPackHash": prev.get("packHash")})
        ok("V-23 apply adds look", ap.get("ok") is True and ap.get("added") == 1
           and ap.get("undoAvailable") is True, ap)
        listed = call("GET", "/video/color-look-library")
        ok("V-23 list shows imported look", listed.get("count") == 1
           and (listed.get("looks") or [{}])[0].get("name") == name, listed)
        call("POST", "/video/color-look-library/remove", {"id": (listed.get("looks") or [{}])[0].get("id")})
        call("POST", "/video/edit", {"action": "color", "op": "set", "id": clip, "exposure": 0.9})
        saved2 = call("POST", "/video/color-look-library/save", {"name": name, "clipID": clip})
        ok("V-23 conflict seed", saved2.get("ok") is True, saved2)
        prev2 = call("POST", "/video/look-library/pack/preview", {"packURL": pack_path})
        ok("V-23 preview conflict", prev2.get("ok") is True
           and prev2.get("counts", {}).get("conflict") == 1, prev2)
        rc = call("POST", "/video/look-library/pack/apply", {
            "planID": prev2.get("planID"), "confirm": True,
            "resolutions": [{"index": 0, "action": "replace"}]})
        ok("V-23 replace needs confirmReplace", rc.get("ok") is False
           and rc.get("code") == "replace-confirm-required", rc)
        rn = call("POST", "/video/look-library/pack/apply", {
            "planID": prev2.get("planID"), "confirm": True,
            "resolutions": [{"index": 0, "action": "rename"}]})
        ok("V-23 conflict rename applies", rn.get("ok") is True and rn.get("renamed") == 1, rn)
        undone = call("POST", "/video/look-library/pack/undo", {})
        ok("V-23 undo restores library", undone.get("ok") is True and undone.get("restored") == 1, undone)
        listed2 = call("GET", "/video/color-look-library")
        ok("V-23 undo leaves original conflict look", listed2.get("count") == 1, listed2)
        bad = call("POST", "/video/look-library/pack/preview", {"packURL": str(work / "missing")})
        ok("V-23 invalid pack path", bad.get("ok") is False and bad.get("code") in ("path-invalid", "read-failed"), bad)
    finally:
        call("POST", "/diag/video-look-library-pack/reset", {})
        call("POST", "/diag/video-colorlook-library/reset", {})
        shutil.rmtree(work, ignore_errors=True)


# ---------------------------------------------------------------------------
# I-22 batch watermark per-item override
# ---------------------------------------------------------------------------

def area_image_watermark_overrides():
    work = pathlib.Path(tempfile.mkdtemp(prefix="v0951-watermark-"))
    src = work / "src"
    src.mkdir()
    (src / "good.png").write_bytes(make_png1())
    (src / "bad.png").write_bytes(b"not a png at all")
    job_ids = []
    wm = {"kind": "text", "text": "Base", "imagePath": "", "position": 8, "opacity": 0.6,
          "scale": 0.04, "rotation": 0, "tile": False, "tileSpacing": 0.25, "colorHex": "#FFFFFF"}
    try:
        started = call("POST", "/image/batch-watermark/start", {"folder": str(src), "watermark": wm})
        ok("I-22 start batch", started.get("ok") is True and started.get("jobID"), started)
        job_id = started.get("jobID")
        if not job_id:
            return
        job_ids.append(job_id)
        man = wait_until(lambda: call("GET", f"/image/batch-watermark/manifest?jobID={job_id}"),
                         lambda m: m.get("jobState") in ("done", "failed", "cancelled"), timeout=30)
        items = man.get("items") or []
        failed = next((it for it in items if it.get("state") == "failed"), None)
        good = next((it for it in items if it.get("state") == "done"), None)
        ok("I-22 batch manifest mixed states", man.get("ok") is True and man.get("jobState") == "done"
           and failed is not None and good is not None
           and failed.get("effectiveSource") == "batch", man)
        if not failed:
            return
        item_id = failed.get("id")
        custom = dict(wm)
        custom["text"] = "Custom"
        custom["opacity"] = 0.3
        ov = call("POST", "/image/batch-watermark/override", {
            "jobID": job_id, "itemID": item_id, "params": custom})
        ok("I-22 set override on failed item", ov.get("ok") is True and ov.get("override") is True
           and ov.get("effectiveSource") == "custom", ov)
        man2 = call("GET", f"/image/batch-watermark/manifest?jobID={job_id}")
        it2 = next((it for it in man2.get("items") or [] if it.get("id") == item_id), {})
        ok("I-22 manifest reflects override",
           it2.get("effectiveSource") == "custom"
           and (it2.get("effectiveParams") or {}).get("text") == "Custom"
           and (it2.get("override") or {}).get("opacity") == 0.3, it2)
        done_edit = call("POST", "/image/batch-watermark/override", {
            "jobID": job_id, "itemID": good.get("id"), "params": custom})
        ok("I-22 done item rejects override", done_edit.get("ok") is False
           and done_edit.get("code") == "item-done", done_edit)
        bad_ov = dict(custom); bad_ov["text"] = ""
        bad = call("POST", "/image/batch-watermark/override", {
            "jobID": job_id, "itemID": item_id, "params": bad_ov})
        ok("I-22 invalid override rejected", bad.get("ok") is False
           and bad.get("code") == "invalid-override", bad)
        base = call("POST", "/image/batch-watermark/base-operation", {"jobID": job_id, "params": dict(wm, text="Base2")})
        ok("I-22 base update keeps custom override", base.get("ok") is True and base.get("affectedCount") == 0, base)
        man3 = call("GET", f"/image/batch-watermark/manifest?jobID={job_id}")
        it3 = next((it for it in man3.get("items") or [] if it.get("id") == item_id), {})
        ok("I-22 custom override survives base update",
           (it3.get("override") or {}).get("text") == "Custom"
           and (man3.get("operation") or {}).get("text") == "Base2", man3.get("operation"))
        cleared = call("POST", "/image/batch-watermark/override/clear", {"jobID": job_id})
        ok("I-22 clear all overrides", cleared.get("ok") is True and cleared.get("cleared") == 1, cleared)
        man4 = call("GET", f"/image/batch-watermark/manifest?jobID={job_id}")
        it4 = next((it for it in man4.get("items") or [] if it.get("id") == item_id), {})
        ok("I-22 cleared override back to batch", it4.get("effectiveSource") == "batch"
           and it4.get("override") is None, it4)
    finally:
        shutil.rmtree(work, ignore_errors=True)


# ---------------------------------------------------------------------------
# O-24 XLSX sheet protection
# ---------------------------------------------------------------------------

def make_protected_xlsx(path, workbook_locked=False):
    ct = ('<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
          '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
          '<Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>')
    rels = ('<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>')
    prot = '<workbookProtection lockStructure="1" workbookPassword="ABCD"/>' if workbook_locked else ''
    workbook = ('<?xml version="1.0" encoding="UTF-8"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
                'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
                + prot +
                '<sheets><sheet name="Locked" sheetId="1" r:id="rId1"/><sheet name="Open" sheetId="2" r:id="rId2"/></sheets></workbook>')
    wrels = ('<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
             '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
             '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/></Relationships>')
    s1 = ('<?xml version="1.0" encoding="UTF-8"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
          '<sheetProtection sheet="1" objects="1"/>'
          '<sheetData><row r="1"><c r="A1"><v>1</v></c></row></sheetData></worksheet>')
    s2 = ('<?xml version="1.0" encoding="UTF-8"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
          '<sheetData><row r="1"><c r="A1"><v>2</v></c></row></sheetData></worksheet>')
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", ct)
        z.writestr("_rels/.rels", rels)
        z.writestr("xl/workbook.xml", workbook)
        z.writestr("xl/_rels/workbook.xml.rels", wrels)
        z.writestr("xl/worksheets/sheet1.xml", s1)
        z.writestr("xl/worksheets/sheet2.xml", s2)


def area_xlsx_sheet_protection():
    work = pathlib.Path(tempfile.mkdtemp(prefix="v0951-xlsx-"))
    try:
        book = work / "protected.xlsx"
        make_protected_xlsx(book)
        sheets = call("GET", f"/spreadsheet/sheets?path={book}")
        rows = sheets.get("sheets") or []
        ok("O-24 inspect protection flags", sheets.get("ok") is True and len(rows) == 2
           and rows[0].get("protected") is True and rows[1].get("protected") is False
           and sheets.get("structureProtected") is False, sheets)
        before = book.read_bytes()
        rej = call("POST", "/documents/spreadsheet/sheet-op", {
            "path": str(book), "op": "rename", "sheet": 1, "name": "Hacked"})
        ok("O-24 protected rename rejected zero-write", rej.get("ok") is False
           and rej.get("code") == "sheet-protected" and book.read_bytes() == before, rej)
        dup = call("POST", "/documents/spreadsheet/sheet-op", {
            "path": str(book), "op": "duplicate", "sheet": 1, "name": "Copy"})
        ok("O-24 protected duplicate rejected", dup.get("ok") is False
           and dup.get("code") == "sheet-protected" and book.read_bytes() == before, dup)
        cond = call("POST", "/documents/xlsx/conditional", {
            "path": str(book), "sheet": 1,
            "add": [{"sqref": "A1", "type": "cellIs", "operator": "greaterThan", "value": "0", "fill": "FFC6EFCE"}]})
        ok("O-24 protected conditional write rejected", cond.get("ok") is False
           and cond.get("code") == "sheet-protected" and book.read_bytes() == before, cond)
        open_rename = call("POST", "/documents/spreadsheet/sheet-op", {
            "path": str(book), "op": "rename", "sheet": 2, "name": "Open2"})
        ok("O-24 unprotected sibling sheet rename allowed", open_rename.get("ok") is True
           and book.read_bytes() != before, open_rename)
        if open_rename.get("ok") is True:
            with zipfile.ZipFile(book) as z:
                xml = z.read("xl/worksheets/sheet1.xml").decode()
            ok("O-24 protection XML preserved on write", '<sheetProtection sheet="1"' in xml, xml[:300])
        locked_book = work / "locked-structure.xlsx"
        make_protected_xlsx(locked_book, workbook_locked=True)
        before2 = locked_book.read_bytes()
        add_locked = call("POST", "/documents/spreadsheet/sheet-op", {
            "path": str(locked_book), "op": "add", "name": "NewSheet"})
        ok("O-24 workbook lockStructure blocks add zero-write", add_locked.get("ok") is False
           and add_locked.get("code") == "sheet-protected" and locked_book.read_bytes() == before2, add_locked)
        open_book = work / "open.xlsx"
        make_protected_xlsx(open_book)
        # sheet1 is protected, sheet2 open; add should still be allowed (no structure lock).
        added = call("POST", "/documents/spreadsheet/sheet-op", {
            "path": str(open_book), "op": "add", "name": "Third"})
        ok("O-24 add sheet allowed without workbook lock", added.get("ok") is True, added)
    finally:
        shutil.rmtree(work, ignore_errors=True)


# ---------------------------------------------------------------------------
# P-23 promotion calendar ICS import / read-only layer
# ---------------------------------------------------------------------------

def area_promotion_calendar_ics_import():
    work = pathlib.Path(tempfile.mkdtemp(prefix="v0951-ics-"))
    tag = uuid.uuid4().hex[:6]
    today = time.strftime("%Y%m%d")
    ics = work / "team.ics"
    ics.write_text(
        "BEGIN:VCALENDAR\r\nVERSION:2.0\r\n"
        "BEGIN:VEVENT\r\nUID:evt-new-1\r\nDTSTART;VALUE=DATE:20270303\r\nSUMMARY:External New\r\nEND:VEVENT\r\n"
        "BEGIN:VEVENT\r\nUID:evt-2\r\nDTSTART:20270304T140000Z\r\nDTEND:20270304T150000Z\r\nSUMMARY:Team Launch\r\nEND:VEVENT\r\n"
        "BEGIN:VEVENT\r\nUID:evt-3\r\nDTSTART:20270305T090000Z\r\nRRULE:FREQ=DAILY\r\nSUMMARY:Repeating\r\nEND:VEVENT\r\n"
        "BEGIN:VEVENT\r\nUID:evt-4\r\nDTSTART:20270306T250000Z\r\nSUMMARY:Bad\r\nEND:VEVENT\r\n"
        "END:VCALENDAR\r\n", encoding="utf-8")
    try:
        call("POST", "/diag/promotion-ics-import/reset", {})
        prev = call("POST", "/promotion/calendar/ics/import/preview", {"path": str(ics)})
        counts = prev.get("counts") or {}
        ok("P-23 preview counts", prev.get("ok") is True and counts.get("parsed") == 2
           and counts.get("new") == 2 and counts.get("invalid") == 1
           and counts.get("skippedRecurrence") == 1, prev)
        ok("P-23 source hash present", prev.get("sourceSHA256") and len(prev.get("sourceSHA256")) == 64, prev)
        bad_path = call("POST", "/promotion/calendar/ics/import/preview", {"path": str(work / "nope.txt")})
        ok("P-23 non-ics rejected", bad_path.get("ok") is False
           and bad_path.get("code") == "path-invalid", bad_path)
        no_conf = call("POST", "/promotion/calendar/ics/import/apply", {"path": str(ics)})
        ok("P-23 apply requires confirm", no_conf.get("ok") is False
           and no_conf.get("code") == "confirm-required", no_conf)
        ap = call("POST", "/promotion/calendar/ics/import/apply", {"path": str(ics), "confirm": True})
        ok("P-23 apply stores external layer", ap.get("ok") is True and ap.get("imported") == 2
           and (ap.get("layer") or {}).get("eventCount") == 2, ap)
        layer = call("GET", "/promotion/calendar/external")
        evs = (layer.get("layer") or {}).get("events") or []
        ok("P-23 external layer readable", layer.get("ok") is True and len(evs) == 2
           and {e.get("uid") for e in evs} == {"evt-new-1", "evt-2"} and (layer.get("layer") or {}).get("sourceName") == "team.ics", layer)
        local = call("POST", "/promotion/calendar/ics/import/preview", {"path": str(ics)})
        ok("P-23 preview local entries untouched", local.get("ok") is True
           and (local.get("counts") or {}).get("parsed") == 2, local)
        no_clear = call("POST", "/promotion/calendar/external/clear", {})
        ok("P-23 clear requires confirm", no_clear.get("ok") is False
           and no_clear.get("code") == "confirm-required", no_clear)
        cleared = call("POST", "/promotion/calendar/external/clear", {"confirm": True})
        ok("P-23 clear external layer", cleared.get("ok") is True and cleared.get("cleared") == 2, cleared)
        layer2 = call("GET", "/promotion/calendar/external")
        ok("P-23 external layer empty after clear", layer2.get("ok") is True and layer2.get("layer") is None, layer2)
        empty_clear = call("POST", "/promotion/calendar/external/clear", {"confirm": True})
        ok("P-23 clearing empty layer", empty_clear.get("ok") is False
           and empty_clear.get("code") == "empty-layer", empty_clear)
        _ = (tag, today)
    finally:
        call("POST", "/diag/promotion-ics-import/reset", {})
        shutil.rmtree(work, ignore_errors=True)


AREAS = {
    "webapp-pack": area_webapp_pack,
    "agent-sidebar-search": area_agent_sidebar_search,
    "agent-task-pages": area_agent_task_pages,
    "schedule-dst-report": area_schedule_dst_report,
    "video-look-library-pack": area_video_look_library_pack,
    "image-watermark-overrides": area_image_watermark_overrides,
    "xlsx-sheet-protection": area_xlsx_sheet_protection,
    "promotion-calendar-ics-import": area_promotion_calendar_ics_import,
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
    print(f"\nv0.9.51 E2E ({','.join(only) or 'all'}): {len(checks)-len(failed)}/{len(checks)} 通过")
    for l in failed:
        print("  ✗", l)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
