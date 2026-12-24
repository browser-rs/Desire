#!/usr/bin/env python3
"""v0.9.52 八项定向 E2E（封闭实例 + 桥；不占前台/不联网真实服务）。

用法：python3 tests/v0952-e2e.py --only <area>
areas: reading-list-migration / skill-toggle / dpp-studio-draft-library /
       task-edit / video-draft-isolation / image-batch-overrides /
       xlsx-sheet-delete-rewrite / promotion-account-health
"""
import hashlib
import http.server
import json
import os
import pathlib
import plistlib
import re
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
UUID_RE = re.compile(r"[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}")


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


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def fnv16(text):
    h = 0xcbf29ce484222325
    for b in text.encode("utf-8"):
        h ^= b
        h = (h * 0x100000001b3) & 0xffffffffffffffff
    return f"{h:016x}"


def make_png(path, width=640, height=480, color="red"):
    subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi",
                    "-i", f"color=c={color}:s={width}x{height}", "-frames:v", "1",
                    "-y", str(path)], check=True)


# ---------------------------------------------------------------------------
# B-25 Reading list migration
# ---------------------------------------------------------------------------

def rl_normalize(url):
    # Mirror of ReadingListPortableCore.normalizedURL for fixture construction.
    from urllib.parse import urlsplit, urlunsplit
    parts = urlsplit(url.strip())
    scheme = parts.scheme.lower()
    host = (parts.hostname or "").lower()
    port = parts.port
    if (scheme == "http" and port == 80) or (scheme == "https" and port == 443):
        port = None
    netloc = host + (f":{port}" if port else "")
    path = parts.path or "/"
    return urlunsplit((scheme, netloc, path, parts.query, ""))


def rl_url_hash(url):
    return hashlib.sha256(rl_normalize(url).encode("utf-8")).hexdigest()


def rl_checksum(items):
    canon = json.dumps(items, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(canon.encode("utf-8")).hexdigest()


def rl_pack(items):
    return {
        "schema": "desire-readinglist/1",
        "createdAt": "2026-12-24T00:00:00Z",
        "appVersion": "0.9.52",
        "count": len(items),
        "items": items,
        "checksum": rl_checksum(items),
    }


def rl_entry(title, url, *, is_read=False, summary=None, tags=None, saved=None):
    out = {"title": title, "url": url, "isRead": is_read, "tags": tags or []}
    if summary is not None:
        out["summary"] = summary
    if saved is not None:
        out["savedDate"] = saved
    out["urlHash"] = rl_url_hash(url)
    return out


def area_reading_list_migration():
    work = pathlib.Path(tempfile.mkdtemp(prefix="v0952-rl-"))
    added = []
    baseline = {i.get("url") for i in call("GET", "/reading-list").get("items") or []}
    tag = uuid.uuid4().hex[:6]
    url_a = f"https://rl-{tag}.example.com/a"
    url_b = f"https://rl-{tag}.example.com/b"
    url_c = f"https://rl-{tag}.example.com/c"
    url_cred = f"https://user:pw@rl-{tag}.example.com/secret"
    try:
        call("POST", "/diag/reading-list-pack/reset", {})
        call("POST", "/reading-list/add", {"title": "Alpha", "url": url_a})
        call("POST", "/reading-list/add", {"title": "Beta", "url": url_b})
        added = [url_a, url_b]
        call("POST", "/reading-list/tags", {"url": url_a, "tags": ["work", "design"]})
        call("POST", "/reading-list/progress", {"url": url_a, "ratio": 0.4})

        exp_path = work / "all.desire-readinglist"
        exp = call("POST", "/reading-list/export", {"path": str(exp_path), "scope": "all", "format": "json"})
        raw = json.loads(exp_path.read_text()) if exp_path.exists() else {}
        my_raw = [i for i in raw.get("items", []) if i.get("url") in (url_a, url_b)]
        ok("B-25 export json pack", exp.get("ok") is True and exp.get("format") == "json"
           and exp.get("count", 0) >= 2 and len(exp.get("sha256", "")) == 64
           and raw.get("schema") == "desire-readinglist/1" and len(my_raw) == 2, exp)
        text = exp_path.read_text()
        ok("B-25 export field whitelist (no cache/progress/internal ids)",
           "cachedFile" not in text and "progress" not in text and "cachedAt" not in text
           and '"id"' not in text and "webarchive" not in text
           and any(e.get("tags") == ["work", "design"] for e in my_raw)
           and all(e.get("urlHash") for e in my_raw), my_raw)
        again = call("POST", "/reading-list/export", {"path": str(exp_path)})
        ok("B-25 export refuses overwrite", again.get("ok") is False
           and again.get("code") == "file-exists", again)
        html_path = work / "all.html"
        exp_h = call("POST", "/reading-list/export", {"path": str(html_path), "scope": "all", "format": "html"})
        html_text = html_path.read_text() if html_path.exists() else ""
        ok("B-25 export html", exp_h.get("ok") is True and "NETSCAPE-Bookmark-file" in html_text
           and "ADD_DATE=" in html_text and 'TAGS="work,design"' in html_text
           and url_a in html_text, exp_h)
        filt = call("POST", "/reading-list/export", {
            "path": str(work / "filtered.desire-readinglist"), "scope": "filtered",
            "query": f"rl-{tag}.example.com/a"})
        ok("B-25 export filtered scope", filt.get("ok") is True and filt.get("count") == 1, filt)
        unread = call("POST", "/reading-list/export", {
            "path": str(work / "unread.desire-readinglist"), "scope": "unread"})
        ok("B-25 export unread scope", unread.get("ok") is True and unread.get("count", 0) >= 2, unread)

        # Preview: duplicates (unchanged) then a mutated pack with conflict/new/duplicate/invalid
        prev0 = call("POST", "/reading-list/import/preview", {"path": str(exp_path)})
        counts0 = prev0.get("counts") or {}
        ok("B-25 preview existing pack -> duplicates", prev0.get("ok") is True
           and counts0.get("duplicate", 0) >= 2 and counts0.get("new") == 0, prev0)
        plan_id = prev0.get("planID")
        entries0 = prev0.get("entries") or []
        idx_a = next((e["index"] for e in entries0 if e.get("url") == url_a), None)
        no_confirm = call("POST", "/reading-list/import/apply", {"planID": plan_id})
        ok("B-25 apply requires confirm", no_confirm.get("ok") is False
           and no_confirm.get("code") == "confirm-required", no_confirm)
        nothing = call("POST", "/reading-list/import/apply", {"planID": plan_id, "confirm": True})
        ok("B-25 nothing-to-apply when only duplicates", nothing.get("ok") is False
           and nothing.get("code") == "nothing-to-apply", nothing)

        items = [
            rl_entry("Alpha v2", url_a, tags=["work", "design"], summary="new summary"),
            rl_entry("Gamma", url_c, tags=["inbox"]),
            rl_entry("Beta", url_b),
        ]
        pack_path = work / "mutated.desire-readinglist"
        pack_path.write_text(json.dumps(rl_pack(items), ensure_ascii=False))
        before = {i.get("url"): i for i in call("GET", "/reading-list").get("items") or []}
        prev = call("POST", "/reading-list/import/preview", {"path": str(pack_path)})
        counts = prev.get("counts") or {}
        rows = {e.get("url"): e for e in prev.get("entries") or []}
        ok("B-25 preview classifies new/conflict/duplicate", prev.get("ok") is True
           and counts.get("new") == 1 and counts.get("conflict") == 1 and counts.get("duplicate") == 1
           and rows.get(url_a, {}).get("status") == "conflict"
           and "title" in (rows.get(url_a, {}).get("differences") or [])
           and rows.get(url_c, {}).get("status") == "new", prev)
        after_prev = {i.get("url"): i for i in call("GET", "/reading-list").get("items") or []}
        ok("B-25 preview is zero-write", after_prev == before)
        conflict_idx = rows[url_a]["index"]
        ap_skip = call("POST", "/reading-list/import/apply", {
            "planID": prev.get("planID"), "confirm": True,
            "resolutions": [{"index": conflict_idx, "action": "skip"}]})
        ok("B-25 apply skip conflict adds new only", ap_skip.get("ok") is True
           and ap_skip.get("added") == 1 and ap_skip.get("replaced") == 0
           and ap_skip.get("skipped") == 2 and ap_skip.get("undoAvailable") is True, ap_skip)
        now = {i.get("url"): i for i in call("GET", "/reading-list").get("items") or []}
        ok("B-25 skip leaves existing title; new added",
           now.get(url_a, {}).get("title") == "Alpha" and url_c in now
           and now[url_c].get("tags") == ["inbox"], (now.get(url_a), now.get(url_c)))
        added.append(url_c)
        undo = call("POST", "/reading-list/import/undo", {})
        restored = {i.get("url"): i for i in call("GET", "/reading-list").get("items") or []}
        ok("B-25 undo restores exact snapshot", undo.get("ok") is True
           and restored == before and url_c not in restored, undo)
        undo2 = call("POST", "/reading-list/import/undo", {})
        ok("B-25 second undo unavailable", undo2.get("ok") is False
           and undo2.get("code") == "undo-unavailable", undo2)

        prev2 = call("POST", "/reading-list/import/preview", {"path": str(pack_path)})
        idx_a2 = next(e["index"] for e in prev2.get("entries") or [] if e.get("url") == url_a)
        ap_rep = call("POST", "/reading-list/import/apply", {
            "planID": prev2.get("planID"), "confirm": True,
            "resolutions": [{"index": idx_a2, "action": "replace"}]})
        now2 = {i.get("url"): i for i in call("GET", "/reading-list").get("items") or []}
        ok("B-25 apply replace updates title/tags/summary keeps id/isRead",
           ap_rep.get("ok") is True and ap_rep.get("replaced") == 1 and ap_rep.get("added") == 1
           and now2.get(url_a, {}).get("title") == "Alpha v2"
           and now2.get(url_a, {}).get("summary") == "new summary"
           and now2.get(url_a, {}).get("id") == before[url_a].get("id")
           and now2.get(url_a, {}).get("read") == before[url_a].get("read"), (ap_rep, now2.get(url_a)))
        added.append(url_c)
        call("POST", "/reading-list/import/undo", {})

        # tampered checksum / bad schema / bad entries / stale plan
        tampered = work / "tampered.desire-readinglist"
        bad = rl_pack([rl_entry("X", f"https://rl-{tag}.example.com/x")])
        bad["checksum"] = "0" * 64
        tampered.write_text(json.dumps(bad))
        tprev = call("POST", "/reading-list/import/preview", {"path": str(tampered)})
        ok("B-25 tampered checksum rejected", tprev.get("ok") is False
           and tprev.get("code") == "checksum-mismatch", tprev)
        schema_bad = work / "schema.desire-readinglist"
        sbad = rl_pack([rl_entry("X", f"https://rl-{tag}.example.com/x")])
        sbad["schema"] = "other-pack/9"
        schema_bad.write_text(json.dumps(sbad))
        sprev = call("POST", "/reading-list/import/preview", {"path": str(schema_bad)})
        ok("B-25 bad schema rejected", sprev.get("ok") is False
           and sprev.get("code") == "invalid-schema", sprev)
        inv_path = work / "invalid.desire-readinglist"
        inv_items = [rl_entry("Bad", url_cred), rl_entry("Js", "javascript:alert(1)")]
        inv_path.write_text(json.dumps(rl_pack(inv_items)))
        iprev = call("POST", "/reading-list/import/preview", {"path": str(inv_path)})
        icounts = iprev.get("counts") or {}
        ipcodes = {e.get("code") for e in iprev.get("entries") or []}
        ok("B-25 invalid entries classified", iprev.get("ok") is True
           and icounts.get("invalid") == 2 and {"url-credentials", "invalid-url"} <= ipcodes, iprev)
        gone = call("POST", "/reading-list/import/preview", {"path": str(work / "missing.json")})
        ok("B-25 missing file path-invalid", gone.get("ok") is False
           and gone.get("code") == "path-invalid", gone)

        prev3 = call("POST", "/reading-list/import/preview", {"path": str(pack_path)})
        call("POST", "/reading-list/add", {"title": "Shift", "url": f"https://rl-{tag}.example.com/shift"})
        added.append(f"https://rl-{tag}.example.com/shift")
        stale = call("POST", "/reading-list/import/apply", {"planID": prev3.get("planID"), "confirm": True})
        ok("B-25 stale plan rejected zero-write", stale.get("ok") is False
           and stale.get("code") == "stale-plan", stale)
        wrong = call("POST", "/reading-list/import/apply", {"planID": str(uuid.uuid4()), "confirm": True})
        ok("B-25 unknown plan rejected", wrong.get("ok") is False
           and wrong.get("code") == "plan-not-found", wrong)

        # HTML import preview/apply into empty-ish store
        hprev = call("POST", "/reading-list/import/preview", {"path": str(html_path)})
        ok("B-25 HTML preview works", hprev.get("ok") is True
           and (hprev.get("counts") or {}).get("duplicate", 0) >= 2, hprev)

        # Safari reading list fixture import
        safari = work / "Safari"
        safari.mkdir()
        plist = {
            "WebBookmarks": [
                {"WebBookmarkType": "WebBookmarkTypeList", "Title": "BookmarksBar",
                 "Children": [
                     {"WebBookmarkType": "WebBookmarkTypeLeaf", "Title": "Bm",
                      "URLString": "https://bookmark.example.com/x",
                      "URIDictionary": {"title": "Bm"}},
                 ]},
                {"WebBookmarkType": "WebBookmarkTypeList", "Title": "com.apple.ReadingList",
                 "Children": [
                     {"WebBookmarkType": "WebBookmarkTypeLeaf",
                      "URLString": f"https://rl-{tag}.example.com/safari",
                      "URIDictionary": {"title": "Safari Read"}},
                     {"WebBookmarkType": "WebBookmarkTypeLeaf", "Title": "Bad",
                      "URLString": "javascript:alert(1)"},
                 ]},
            ]
        }
        (safari / "Bookmarks.plist").write_bytes(plistlib.dumps(plist))
        ip = call("POST", "/import/preview", {"path": str(safari)})
        ok("B-25 Safari preview separates reading list", ip.get("ok") is not False
           and ip.get("bookmarks") == 1 and ip.get("readingList") == 1
           and ip.get("source") == "safari", ip)
        before_bm = {e.get("url") for e in call("GET", "/bookmarks").get("entries") or []}
        ir = call("POST", "/import/run", {"path": str(safari), "bookmarks": False,
                                          "history": False, "settings": False,
                                          "readingList": True})
        rl_after = {i.get("url") for i in call("GET", "/reading-list").get("items") or []}
        bm_after = {e.get("url") for e in call("GET", "/bookmarks").get("entries") or []}
        safari_url = f"https://rl-{tag}.example.com/safari"
        ok("B-25 Safari import adds to reading list only",
           ir.get("ok") is True and ir.get("readingListImported") == 1
           and safari_url in rl_after and bm_after == before_bm, (ir, bm_after - before_bm))
        added.append(safari_url)
        ir2 = call("POST", "/import/run", {"path": str(safari), "bookmarks": False,
                                           "history": False, "settings": False,
                                           "readingList": True})
        ok("B-25 Safari re-import skips duplicate", ir2.get("ok") is True
           and ir2.get("readingListSkipped") == 1, ir2)
    finally:
        call("POST", "/diag/reading-list-pack/reset", {})
        for url in added:
            try:
                call("POST", "/reading-list/remove", {"url": url})
            except Exception:
                pass
        for url in (url_a, url_b, url_c, url_cred):
            try:
                call("POST", "/reading-list/remove", {"url": url})
            except Exception:
                pass
        shutil.rmtree(work, ignore_errors=True)


# ---------------------------------------------------------------------------
# A-23 Skill toggle
# ---------------------------------------------------------------------------

def area_skill_toggle():
    name = f"v0952-skill-{uuid.uuid4().hex[:6]}"
    disabled = False
    try:
        body = ("---\n"
                f"name: {name}\n"
                "description: v0952 toggle fixture\n"
                "---\n"
                "Do the toggle fixture thing.\n")
        w = call("POST", "/skills/file/write", {"path": f"{name}.md", "content": body})
        reload = call("POST", "/skills/reload", {})
        listed = call("GET", "/skills")
        row = next((s for s in listed.get("skills") or [] if s.get("name") == name), {})
        base_disabled = listed.get("disabledCount", 0)
        ok("A-23 install fixture skill and list enabled", w.get("ok") is True and reload.get("ok") is True
           and row.get("enabled") is True and isinstance(base_disabled, int), (w, row, base_disabled))
        sec0 = call("GET", "/diag/skills-section")
        ok("A-23 skills prompt section includes enabled skill",
           sec0.get("ok") is True and name in (sec0.get("text") or "")
           and sec0.get("chars", 0) > 0, sec0)
        dis = call("POST", "/skills/enabled", {"name": name, "enabled": False})
        disabled = True
        ok("A-23 disable skill", dis.get("ok") is True and dis.get("enabled") is False
           and dis.get("disabledCount", 0) == base_disabled + 1, dis)
        listed2 = call("GET", "/skills")
        row2 = next((s for s in listed2.get("skills") or [] if s.get("name") == name), {})
        ok("A-23 list reports enabled=false", row2.get("enabled") is False
           and listed2.get("disabledCount", 0) == base_disabled + 1, row2)
        sec1 = call("GET", "/diag/skills-section")
        ok("A-23 disabled skill hidden from prompt skills section",
           sec1.get("ok") is True and name not in (sec1.get("text") or "")
           and sec1.get("count") == sec0.get("count", 0) - 1, sec1)
        tc = call("POST", "/diag/tool-chain", {"steps": [
            {"tool": "listSkills", "args": {}},
            {"tool": "useSkill", "args": {"name": name, "inputs": {}}}]})
        txt = tc.get("text") or tc.get("value") or json.dumps(tc, ensure_ascii=False)
        ok("A-23 listSkills excludes disabled skill", f"- {name}:" not in txt, txt[:500])
        ok("A-23 useSkill refuses disabled skill",
           ("disabled" in txt) and (f"Skill '{name}' is disabled" in txt), txt[:600])
        re = call("POST", "/skills/reload", {})
        listed3 = call("GET", "/skills")
        row3 = next((s for s in listed3.get("skills") or [] if s.get("name") == name), {})
        ok("A-23 disabled state survives reload", re.get("ok") is True and row3.get("enabled") is False, row3)
        again = call("POST", "/skills/enabled", {"name": name, "enabled": False})
        ok("A-23 disable is idempotent", again.get("ok") is True and again.get("enabled") is False, again)
        unknown = call("POST", "/skills/enabled", {"name": "no-such-skill-v0952", "enabled": False})
        ok("A-23 unknown skill rejected", unknown.get("ok") is not True and bool(unknown.get("error")), unknown)
        eff = call("GET", "/skills/effect-report")
        eff_names = {e.get("name") for e in eff.get("entries") or []}
        ok("A-23 effect report still lists disabled skill", eff.get("empty") is False and name in eff_names, eff)
        contracts = call("GET", f"/skills/contracts?name={name}")
        ok("A-23 contract report still available", contracts.get("ok") is True
           and len(contracts.get("reports") or []) == 1, contracts)
        en = call("POST", "/skills/enabled", {"name": name, "enabled": True})
        disabled = False
        sec2 = call("GET", "/diag/skills-section")
        ok("A-23 re-enable restores prompt section",
           en.get("ok") is True and en.get("enabled") is True
           and name in (sec2.get("text") or ""), en)
        tc2 = call("POST", "/diag/tool-chain", {"steps": [
            {"tool": "useSkill", "args": {"name": name, "inputs": {}}}]})
        txt2 = tc2.get("text") or tc2.get("value") or json.dumps(tc2, ensure_ascii=False)
        ok("A-23 useSkill works after re-enable", f"Skill '{name}' loaded" in txt2, txt2[:400])
        stats = call("GET", "/agent/stats")
        ok("A-23 stats endpoint still reachable", isinstance(stats, dict) and "error" not in stats, stats)
    finally:
        if disabled:
            try:
                call("POST", "/skills/enabled", {"name": name, "enabled": True})
            except Exception:
                pass
        try:
            call("POST", "/skills/delete", {"name": name})
        except Exception:
            pass


# ---------------------------------------------------------------------------
# F-23 DPP Studio draft library
# ---------------------------------------------------------------------------

INSTALLED_PROTO = {
    "views": {"list": {"item": ".card", "fields": {"title": ".title"}}},
    "signals": {"ready": ".ready"},
    "actions": [{"name": "refresh", "effects": "local", "run": "[{\"click\":\".refresh\"}]"}],
}
DRAFT_PROTO_B = {
    "views": {"list": {"item": ".card", "fields": {"title": ".headline"}}},
    "signals": {"ready": ".ready"},
    "actions": [
        {"name": "refresh", "effects": "local", "run": "[{\"click\":\".refresh\"}]"},
        {"name": "opsCompose", "effects": "local", "run": "[{\"click\":\".compose\"}]"},
    ],
}


def area_dpp_studio_draft_library():
    work = pathlib.Path(tempfile.mkdtemp(prefix="v0952-dpp-"))
    tag = uuid.uuid4().hex[:6]
    keys = []
    adapter = f"v0952-adapter-{tag}"
    adapters_before = json.dumps(call("GET", "/dpp/adapters"), sort_keys=True)
    data_dir = pathlib.Path(instance_data_dir() or "")
    sentinel = "V0952SENTINEL-" + tag
    try:
        seed = work / "adapter.json"
        seed.write_text(json.dumps({
            "format": "desire/adapter-1", "name": adapter, "version": 1,
            "hosts": [f"a-{tag}.example"], "pathPrefixes": ["/a/"], "notes": "installed notes",
            "protocolBody": INSTALLED_PROTO,
            "download": {"detail": "regex:a", "perPage": "one"},
        }))
        imp = call("POST", "/dpp/adapters/import", {"path": str(seed)})
        adopters_after_import = json.dumps(call("GET", "/dpp/adapters"), sort_keys=True)
        ok("F-23 seed installed adapter (disabled)", imp.get("ok") is True, imp)
        base = {"baseName": adapter, "initialHost": f"a-{tag}.example"}
        saved_a = call("POST", "/dpp/studio/drafts/save", {
            **base, "name": adapter, "hostsRaw": f"a-{tag}.example",
            "pathPrefixesRaw": "/a/", "notes": f"draft {sentinel}",
            "protocolText": json.dumps(INSTALLED_PROTO), "downloadEnabled": False, "downloadText": "{}",
        })
        key_a = saved_a.get("key")
        if key_a:
            keys.append(key_a)
        saved_b = call("POST", "/dpp/studio/drafts/save", {
            "baseName": adapter, "initialHost": f"b-{tag}.example", "name": adapter + "-b",
            "hostsRaw": f"a-{tag}.example,www.a-{tag}.example", "pathPrefixesRaw": "/b/",
            "notes": f"other {sentinel}", "protocolText": json.dumps(DRAFT_PROTO_B),
            "downloadEnabled": True, "downloadText": "{\"detail\":\"regex:b\"}"})
        key_b = saved_b.get("key")
        if key_b:
            keys.append(key_b)
        ok("F-23 save two drafts", saved_a.get("ok") is True and saved_b.get("ok") is True
           and isinstance(key_a, str) and isinstance(key_b, str) and key_a != key_b,
           (saved_a, saved_b))
        cmp = call("POST", "/dpp/studio/drafts/compare", {"a": key_a, "b": key_b})
        summary = cmp.get("summary") or []
        flags = {f.get("code") for f in (cmp.get("riskFlags") or [])}
        ok("F-23 compare returns structural diff", cmp.get("ok") is True
           and cmp.get("aKey") == key_a and cmp.get("bKey") == key_b
           and cmp.get("protocolUnreadable") is False
           and any("host" in s for s in summary) and any("action" in s for s in summary)
           and "hosts-expanded" in flags and "new-actions" in flags, cmp)
        hosts = cmp.get("hosts") or {}
        actions = (cmp.get("protocol") or {}).get("actions") or {}
        views = (cmp.get("protocol") or {}).get("views") or {}
        ok("F-23 compare hosts/actions/views detail",
           hosts.get("added") == [f"www.a-{tag}.example"]
           and actions.get("added") == ["opsCompose"]
           and views.get("changed") == ["list"], (hosts, actions, views))
        raw_cmp = json.dumps(cmp, ensure_ascii=False)
        ok("F-23 compare never leaks draft bodies/notes", sentinel not in raw_cmp
           and "protocolText" not in raw_cmp and "downloadText" not in raw_cmp)
        same = call("POST", "/dpp/studio/drafts/compare", {"a": key_a, "b": key_a})
        ok("F-23 compare same draft empty summary", same.get("ok") is True
           and (same.get("summary") or []) == [] and same.get("protocolUnreadable") is False, same)
        bad_key = call("POST", "/dpp/studio/drafts/compare", {"a": "not-a-key", "b": key_b})
        ok("F-23 compare invalid key", bad_key.get("ok") is False
           and bad_key.get("code") == "invalid-key", bad_key)
        missing = call("POST", "/dpp/studio/drafts/compare", {"a": "0" * 64, "b": key_b})
        ok("F-23 compare missing draft", missing.get("ok") is False
           and missing.get("code") == "draft-not-found", missing)
        bad_proto = call("POST", "/dpp/studio/drafts/save", {
            "baseName": "bad-" + tag, "initialHost": "bad.example", "name": "bad-" + tag,
            "hostsRaw": "bad.example", "pathPrefixesRaw": "", "notes": "",
            "protocolText": "{not json", "downloadEnabled": False, "downloadText": "{}"})
        bad_key2 = bad_proto.get("key")
        if bad_key2:
            keys.append(bad_key2)
        cmp_bad = call("POST", "/dpp/studio/drafts/compare", {"a": key_a, "b": bad_key2})
        ok("F-23 unreadable protocol flagged", cmp_bad.get("ok") is True
           and cmp_bad.get("protocolUnreadable") is True
           and len(cmp_bad.get("issues") or []) == 1
           and cmp_bad.get("hosts") is None, cmp_bad)
        no_confirm = call("POST", "/dpp/studio/drafts/cleanup", {})
        ok("F-23 cleanup requires confirm", no_confirm.get("ok") is False
           and no_confirm.get("code") == "confirm-required", no_confirm)
        # plant a corrupt draft file next to valid ones
        corrupt_removed = False
        if data_dir:
            draft_dir = data_dir / "dpp-studio-drafts"
            draft_dir.mkdir(parents=True, exist_ok=True)
            corrupt = draft_dir / (("f" * 64) + ".json")
            corrupt.write_text("{broken draft")
        cl = call("POST", "/dpp/studio/drafts/cleanup", {"confirm": True})
        corrupt_removed = (not data_dir) or (not (data_dir / "dpp-studio-drafts" / (("f" * 64) + ".json")).exists())
        listed = call("GET", "/dpp/studio/drafts")
        listed_keys = {d.get("key") for d in listed.get("drafts") or []}
        ok("F-23 cleanup removes only corrupt draft", cl.get("ok") is True
           and cl.get("removed", 0) == 1 and corrupt_removed
           and key_a in listed_keys and key_b in listed_keys and ("f" * 64) not in listed_keys,
           (cl, corrupt_removed, sorted(listed_keys)))
        adapters_after = json.dumps(call("GET", "/dpp/adapters"), sort_keys=True)
        ok("F-23 compare/cleanup never touch adapters", adapters_after == adopters_after_import)
        for key in (key_a, key_b, bad_key2):
            if key:
                call("POST", "/dpp/studio/drafts/discard", {"key": key, "confirm": True})
        keys = []
        after_discard = call("GET", "/dpp/studio/drafts")
        ok("F-23 discard cleanup", key_a not in {d.get("key") for d in after_discard.get("drafts") or []})
    finally:
        for key in keys:
            try:
                call("POST", "/dpp/studio/drafts/discard", {"key": key, "confirm": True})
            except Exception:
                pass
        try:
            call("POST", "/dpp/adapters/remove", {"name": adapter})
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)


# ---------------------------------------------------------------------------
# W-24 Task in-place edit
# ---------------------------------------------------------------------------

def area_task_edit():
    tag = uuid.uuid4().hex[:6]
    names = [f"v0952-a-{tag}", f"v0952-b-{tag}", f"v0952-c-{tag}", f"v0952-d-{tag}",
             f"v0952-hook-{tag}", f"v0952-builtin-{tag}"]
    created = []
    try:
        a, b, c, d, hook, builtin = names
        ca = call("POST", "/agent/tasks/create", {"name": a, "prompt": "do a", "hour": 9, "minute": 0})
        cb = call("POST", "/agent/tasks/create", {"name": b, "prompt": "do b", "hour": 10, "minute": 0,
                                                   "dependsOn": [a]})
        ok("W-24 setup create tasks with dependency", ca.get("ok") is True and cb.get("ok") is True
           and cb.get("dependsOn") == [a], (ca, cb))
        created += [a, b]
        row_a = next((t for t in call("GET", "/agent/tasks").get("tasks") or [] if t.get("name") == a), {})
        id_a = row_a.get("id")
        hist_before = call("GET", f"/agent/tasks/config-history?id={id_a}")
        upd = call("POST", "/agent/tasks/update", {
            "name": a, "newName": a + "-x", "prompt": "do a2",
            "hour": 18, "minute": 30, "enabled": False, "timeZone": "Asia/Shanghai",
            "retries": 2, "dailyTokenBudget": 150000})
        created[0] = a + "-x"
        ok("W-24 update name/prompt/recurrence/enabled/timezone/retries/budget",
           upd.get("ok") is True, upd)
        tasks = call("GET", "/agent/tasks").get("tasks") or []
        ra = next((t for t in tasks if t.get("name") == a + "-x"), {})
        rb = next((t for t in tasks if t.get("name") == b), {})
        ok("W-24 fields applied and id preserved", ra.get("prompt") == "do a2"
           and ra.get("enabled") is False and ra.get("recurrence", "").endswith("18:30")
           and ra.get("timeZone") == "Asia/Shanghai" and ra.get("retries") == 2
           and ra.get("dailyTokenBudget") == 150000 and ra.get("id") == id_a, ra)
        ok("W-24 rename rewrites dependent task reference", rb.get("dependsOn") == [a + "-x"], rb)
        hist_after = call("GET", f"/agent/tasks/config-history?id={id_a}")
        entries = hist_after.get("entries") or []
        ok("W-24 update records config history", hist_after.get("ok") is True
           and len(entries) >= 1 and entries[0].get("current") is True
           and len(entries) >= len(hist_before.get("entries") or []), (hist_before.get("count"), hist_after.get("count")))
        weekly = call("POST", "/agent/tasks/update", {"name": a + "-x", "hour": 8, "minute": 15, "weekday": 2})
        rw = next((t for t in call("GET", "/agent/tasks").get("tasks") or [] if t.get("name") == a + "-x"), {})
        ok("W-24 weekly recurrence", weekly.get("ok") is True
           and "08:15" in (rw.get("recurrence") or "")
           and rw.get("recurrence") != ra.get("recurrence"), (weekly, rw.get("recurrence")))
        miss = call("POST", "/agent/tasks/update", {"name": "no-such-" + tag})
        ok("W-24 missing task", miss.get("ok") is False and miss.get("code") == "task-not-found", miss)
        badname = call("POST", "/agent/tasks/update", {"name": a + "-x", "newName": "  "})
        ok("W-24 invalid name", badname.get("ok") is False and badname.get("code") == "invalid-name", badname)
        badprompt = call("POST", "/agent/tasks/update", {"name": a + "-x", "prompt": "   "})
        ok("W-24 invalid prompt", badprompt.get("ok") is False
           and badprompt.get("code") == "invalid-prompt", badprompt)
        conflict = call("POST", "/agent/tasks/update", {"name": a + "-x", "newName": b})
        ok("W-24 name conflict", conflict.get("ok") is False
           and conflict.get("code") == "name-conflict", conflict)
        badrec = call("POST", "/agent/tasks/update", {"name": a + "-x", "hour": 25, "minute": 0})
        ok("W-24 invalid recurrence", badrec.get("ok") is False
           and badrec.get("code") == "invalid-recurrence", badrec)
        selfchain = call("POST", "/agent/tasks/update", {"name": a + "-x", "chainTo": a + "-x"})
        ok("W-24 self chain rejected", selfchain.get("ok") is False
           and selfchain.get("code") == "graph-invalid", selfchain)
        unknowndep = call("POST", "/agent/tasks/update", {"name": a + "-x", "dependsOn": ["no-such-dep"]})
        ok("W-24 unknown dependency rejected", unknowndep.get("ok") is False
           and unknowndep.get("code") == "graph-invalid", unknowndep)

        cc = call("POST", "/agent/tasks/create", {"name": c, "prompt": "do c", "minutes": 30})
        cd = call("POST", "/agent/tasks/create", {"name": d, "prompt": "do d", "minutes": 40})
        created += [c, d]
        chain1 = call("POST", "/agent/tasks/update", {"name": c, "chainTo": d})
        deps1 = call("POST", "/agent/tasks/update", {"name": d, "dependsOn": [c]})
        ok("W-24 rename/chain/dependency cycle rejected",
           chain1.get("ok") is True and deps1.get("ok") is False
           and deps1.get("code") == "graph-invalid", (chain1, deps1))

        hook_create = call("POST", "/agent/tasks/create", {
            "name": hook, "prompt": "hook run", "minutes": 60,
            "trigger": {"kind": "webhook", "value": "", "requireSignature": True, "requireTimestamp": True}})
        created.append(hook)
        s0 = next((t for t in call("GET", "/agent/tasks/triggers").get("triggers") or []
                   if t.get("name") == hook), {})
        ok("W-24 webhook task setup with signing", hook_create.get("ok") is True
           and s0.get("signingRequired") is True and bool(s0.get("webhookURL"))
           and bool(s0.get("signingSecretHint")), (hook_create, s0))
        hook_upd = call("POST", "/agent/tasks/update", {
            "name": hook, "prompt": "hook run 2", "minutes": 45,
            "trigger": {"kind": "webhook", "value": ""}})
        s1 = next((t for t in call("GET", "/agent/tasks/triggers").get("triggers") or []
                   if t.get("name") == hook), {})
        ok("W-24 same-kind webhook edit preserves token and signing secret",
           hook_upd.get("ok") is True and s1.get("webhookURL") == s0.get("webhookURL")
           and s1.get("signingRequired") is True
           and s1.get("signingSecretHint") == s0.get("signingSecretHint"), (hook_upd, s0, s1))
        hook_sw = call("POST", "/agent/tasks/update", {
            "name": hook, "prompt": "hook run 3",
            "trigger": {"kind": "folder", "value": str(work_dir())}})
        s2 = next((t for t in call("GET", "/agent/tasks/triggers").get("triggers") or []
                   if t.get("name") == hook), {})
        ok("W-24 kind switch clears signing material",
           hook_sw.get("ok") is True and s2.get("kind") == "folder"
           and not s2.get("signingRequired") and not s2.get("webhookURL"), (hook_sw, s2))

        bi = call("POST", "/agent/tasks/create", {"name": builtin, "builtin": "weeklyReport",
                                                   "hour": 8, "minute": 0})
        created.append(builtin)
        bi_upd = call("POST", "/agent/tasks/update", {"name": builtin, "prompt": "x"})
        ok("W-24 builtin task is read-only", bi.get("ok") is True
           and bi_upd.get("ok") is False and bi_upd.get("code") == "builtin-read-only", (bi, bi_upd))
    finally:
        for task in names + ([names[0] + "-x"] if names else []):
            try:
                call("POST", "/agent/tasks/remove", {"name": task})
            except Exception:
                pass


def work_dir():
    return pathlib.Path(instance_data_dir() or "/tmp") / "agent-workspace"


# ---------------------------------------------------------------------------
# V-24 VideoPro draft isolation + library
# ---------------------------------------------------------------------------

def area_video_draft_isolation():
    data_dir = pathlib.Path(instance_data_dir() or "")
    drafts_dir = data_dir / "VideoProDrafts"
    created_tabs = []
    try:
        state = call("POST", "/video/edit", {"action": "state"})
        if state.get("ok") is not True:
            nt = call("POST", "/new-tab", {"url": "desire://videopro"})
            if nt.get("index") is not None:
                created_tabs.append(nt.get("index"))
            state = wait_until(lambda: call("POST", "/video/edit", {"action": "state"}),
                               lambda s: s.get("ok") is True, timeout=12)
        ok("V-24 editor session ready", state.get("ok") is True and bool(state.get("session")), state)
        s1 = state.get("session")
        st1 = call("POST", "/video/edit", {"action": "draft", "op": "status", "session": s1})
        key1 = st1.get("key") or f"untitled-{s1}"
        ok("V-24 default draft key is per-session untitled-<id>",
           key1 == f"untitled-{s1}", st1)
        call("POST", "/video/edit", {"action": "draft", "op": "save", "session": s1})
        listed1 = call("POST", "/video/edit", {"action": "draft", "op": "list"})
        row1 = next((d for d in listed1.get("drafts") or [] if d.get("keyHash") == fnv16(key1)), {})
        ok("V-24 list shows saved draft metadata only",
           listed1.get("ok") is True and row1.get("keyHash") == fnv16(key1)
           and row1.get("current") is True and row1.get("corrupt") is False
           and isinstance(row1.get("title"), str) and "project" not in row1
           and not any(k in row1 for k in ("clips", "tracks", "sources")), listed1)

        nt2 = call("POST", "/new-tab", {"url": "desire://videopro"})
        if nt2.get("index") is not None:
            created_tabs.append(nt2.get("index"))
        state2 = wait_until(lambda: call("POST", "/video/edit", {"action": "state"}),
                            lambda s: s.get("ok") is True and s.get("session") != s1
                            and len(s.get("sessions") or []) >= 2, timeout=12)
        sessions = state2.get("sessions") or []
        s2 = state2.get("session")
        ok("V-24 second editor session distinct", state2.get("ok") is True
           and s2 and s2 != s1 and len(sessions) >= 2
           and {x.get("session") for x in sessions} >= {s1, s2}, sessions)
        key2 = f"untitled-{s2}"
        call("POST", "/video/edit", {"action": "canvas", "op": "set", "width": 640, "height": 360,
                                     "session": s2})
        call("POST", "/video/edit", {"action": "draft", "op": "save", "session": s2})
        listed2 = call("POST", "/video/edit", {"action": "draft", "op": "list"})
        hashes = {d.get("keyHash") for d in listed2.get("drafts") or []}
        ok("V-24 two unsaved sessions write two distinct draft files",
           fnv16(key1) in hashes and fnv16(key2) in hashes
           and fnv16(key1) != fnv16(key2)
           and (drafts_dir / f"{fnv16(key1)}.dtl").is_file()
           and (drafts_dir / f"{fnv16(key2)}.dtl").is_file(), sorted(hashes))
        open2 = call("POST", "/video/edit", {"action": "draft", "op": "open",
                                             "session": s1, "keyHash": fnv16(key2)})
        st_after = call("POST", "/video/edit", {"action": "state", "session": s1})
        ok("V-24 open draft from library loads project without writing project file",
           open2.get("ok") is True and st_after.get("ok") is True
           and st_after.get("file") == ""
           and (st_after.get("canvas") or {}).get("width") == 640
           and (st_after.get("canvas") or {}).get("height") == 360, (open2, st_after.get("canvas")))
        bad_open = call("POST", "/video/edit", {"action": "draft", "op": "open",
                                                "session": s2, "keyHash": "0" * 16})
        ok("V-24 open missing draft rejected", bad_open.get("ok") is not True
           and "draft-not-found" in (bad_open.get("error") or ""), bad_open)

        # legacy global "untitled" migration into a fresh session (requires a real new
        # session: close old editors first so no existing session can claim it twice)
        legacy_hash = fnv16("untitled")
        drafts_dir.mkdir(parents=True, exist_ok=True)
        legacy_file = drafts_dir / f"{legacy_hash}.dtl"
        legacy_file.write_bytes((drafts_dir / f"{fnv16(key2)}.dtl").read_bytes())
        prior = {s1, s2}
        nt3 = call("POST", "/new-tab", {"url": "desire://videopro"})
        if nt3.get("index") is not None:
            created_tabs.append(nt3.get("index"))
        state3 = wait_until(lambda: call("POST", "/video/edit", {"action": "state"}),
                            lambda s: s.get("ok") is True and s.get("session") not in (None, *prior), timeout=12)
        s3 = state3.get("session") or ""
        migrated = wait_until(lambda: not legacy_file.exists(), lambda v: v, timeout=8)
        new_hash = fnv16(f"untitled-{s3}")
        listed3 = call("POST", "/video/edit", {"action": "draft", "op": "list"})
        legacy_row = next((d for d in listed3.get("drafts") or []
                           if d.get("keyHash") == new_hash), {})
        ok("V-24 legacy untitled draft migrated to first fresh session key",
           migrated and (drafts_dir / f"{new_hash}.dtl").is_file()
           and new_hash in {d.get("keyHash") for d in listed3.get("drafts") or []}
           and legacy_row.get("corrupt") is False, (s3, new_hash, listed3))

        # corrupt draft handling + delete/cleanup ops
        corrupt_hash = "00000000000000ab"
        (drafts_dir / f"{corrupt_hash}.dtl").write_text("not a project json")
        listed4 = call("POST", "/video/edit", {"action": "draft", "op": "list"})
        corrupt_row = next((d for d in listed4.get("drafts") or [] if d.get("keyHash") == corrupt_hash), {})
        ok("V-24 corrupt draft flagged in list", listed4.get("corruptCount", 0) >= 1
           and corrupt_row.get("corrupt") is True, listed4)
        corrupt_open = call("POST", "/video/edit", {"action": "draft", "op": "open",
                                                    "session": s1, "keyHash": corrupt_hash})
        ok("V-24 corrupt draft cannot be opened", corrupt_open.get("ok") is not True
           and "draft-not-found" in (corrupt_open.get("error") or ""), corrupt_open)
        clean = call("POST", "/video/edit", {"action": "draft", "op": "cleanup"})
        ok("V-24 cleanup removes corrupt drafts only", clean.get("ok") is True
           and clean.get("removed", 0) >= 1
           and not (drafts_dir / f"{corrupt_hash}.dtl").exists()
           and (drafts_dir / f"{fnv16(key2)}.dtl").is_file(), clean)
        deleted = call("POST", "/video/edit", {"action": "draft", "op": "delete",
                                               "keyHash": fnv16(key2)})
        ok("V-24 delete draft by keyHash", deleted.get("ok") is True
           and not (drafts_dir / f"{fnv16(key2)}.dtl").exists(), deleted)
        deleted_again = call("POST", "/video/edit", {"action": "draft", "op": "delete",
                                                     "keyHash": fnv16(key2)})
        ok("V-24 delete missing draft returns false", deleted_again.get("ok") is False, deleted_again)
    finally:
        for kh in (fnv16(f"untitled-{x}") for x in []):
            _ = kh
        try:
            for h in ([fnv16("untitled")] if (drafts_dir / f"{fnv16('untitled')}.dtl").exists() else []):
                (drafts_dir / f"{h}.dtl").unlink(missing_ok=True)
            (drafts_dir / "00000000000000ab.dtl").unlink(missing_ok=True)
        except Exception:
            pass


# ---------------------------------------------------------------------------
# I-23 Image batch edit overrides + resume
# ---------------------------------------------------------------------------

def area_image_batch_overrides():
    ws = pathlib.Path(call("GET", "/state").get("agentWorkspace") or "/tmp")
    tag = uuid.uuid4().hex[:6]
    folder = ws / f"v0952-img-{tag}"
    folder.mkdir(parents=True, exist_ok=True)
    job_ids = []
    try:
        for i in range(3):
            make_png(folder / f"c{i}.png", 3000, 2000, "green")
        src_sha = {p.name: sha(p) for p in folder.glob("*.png")}
        call("POST", "/diag/image-batch-edit/hold", {"clear": True})
        armed = call("POST", "/diag/image-batch-edit/hold", {"next": True})
        chain = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "batchEditImages",
            "args": {"folder": folder.name, "format": "png", "longEdge": 160, "recursive": True}}]})
        text = chain.get("text") or chain.get("value") or json.dumps(chain, ensure_ascii=False)
        ids = UUID_RE.findall(text)
        job1 = ids[0] if ids else ""
        if job1:
            job_ids.append(job1)
        ok("I-23 start batch with hold armed", chain.get("ok") is True and bool(job1)
           and armed.get("ok") is True, text[:300])
        mf = folder / "Edited" / "manifest.json"

        def read_mf():
            try:
                return json.loads(mf.read_text())
            except Exception:
                return {}
        held = wait_until(read_mf, lambda m: sum(1 for i in m.get("items", [])
                                                  if i.get("state") == "done") >= 1, timeout=25, interval=0.1)
        pending = [i for i in held.get("items", []) if i.get("state") == "pending"]
        ok("I-23 hold after first item", len(pending) == 2, held.get("items"))
        if len(pending) != 2:
            return
        active_ov = call("POST", "/image/batch-edit/override", {
            "jobID": job1, "itemID": pending[0]["id"],
            "operation": {"format": "jpeg", "quality": 0.5, "longEdge": 100}})
        ok("I-23 active job rejects override (job-active)",
           active_ov.get("ok") is False and active_ov.get("code") == "job-active", active_ov)
        cancel = call("POST", "/jobs/cancel", {"id": job1})
        wait_until(lambda: next((j for j in call("GET", "/jobs?limit=50").get("jobs") or []
                                 if j.get("id") == job1), {}).get("state"), lambda s: s in ("cancelled",), timeout=20)
        call("POST", "/diag/image-batch-edit/hold", {"jobID": job1, "release": True})
        view = call("GET", f"/image/batch-edit/manifest?jobID={job1}")
        summary = view.get("summary") or {}
        items = view.get("items") or []
        done_item = next((i for i in items if i["state"] == "done"), {})
        cancelled = [i for i in items if i["state"] == "cancelled"]
        ok("I-23 cancel leaves done output and cancelled remainder",
           cancel.get("ok") is True and summary.get("done") == 1 and summary.get("cancelled") == 2
           and len(cancelled) == 2 and view.get("version") == 2
           and (folder / "Edited" / str(done_item.get("output") or "")).is_file()
           and all(not (folder / "Edited" / str(i.get("output") or "x")).is_file() for i in cancelled),
           (summary, items))
        done_out = folder / "Edited" / str(done_item.get("output") or "")
        done_sha, done_mtime = sha(done_out), os.path.getmtime(done_out)
        done_edit = call("POST", "/image/batch-edit/override", {
            "jobID": job1, "itemID": done_item["id"],
            "operation": {"format": "jpeg", "quality": 0.5}})
        ok("I-23 done item rejects override", done_edit.get("ok") is False
           and done_edit.get("code") == "item-done", done_edit)
        ov = call("POST", "/image/batch-edit/override", {
            "jobID": job1, "itemID": cancelled[0]["id"],
            "operation": {"format": "jpeg", "quality": 0.5, "longEdge": 120}})
        ok("I-23 set override on cancelled item", ov.get("ok") is True, ov)
        view2 = call("GET", f"/image/batch-edit/manifest?jobID={job1}")
        it2 = next(i for i in view2["items"] if i["id"] == cancelled[0]["id"])
        ok("I-23 manifest reflects override/effectiveSource",
           it2.get("override") is True and it2.get("effectiveSource") == "custom"
           and next(i for i in view2["items"] if i["id"] == done_item["id"]).get("effectiveSource") == "batch",
           it2)
        bad_ov = call("POST", "/image/batch-edit/override", {
            "jobID": job1, "itemID": cancelled[1]["id"],
            "operation": {"format": "jpeg", "quality": 0.5, "cutout": True}})
        ok("I-23 invalid override rejected with reason", bad_ov.get("ok") is False
           and bad_ov.get("code") == "invalid-override"
           and bad_ov.get("reason") == "invalid-cutout-format", bad_ov)
        base = call("POST", "/image/batch-edit/base-operation", {
            "jobID": job1, "operation": {"format": "png", "quality": 0.7}})
        view3 = call("GET", f"/image/batch-edit/manifest?jobID={job1}")
        it3 = next(i for i in view3["items"] if i["id"] == cancelled[0]["id"])
        base_item = next(i for i in view3["items"] if i["id"] == cancelled[1]["id"])
        ok("I-23 base update keeps existing override and counts only base-following items",
           base.get("ok") is True and base.get("affected") == 1
           and it3.get("override") is True and base_item.get("effectiveSource") == "batch",
           (base, it3, base_item))
        # clear then re-set for the runtime resume test
        cleared = call("POST", "/image/batch-edit/override/clear", {
            "jobID": job1, "itemID": cancelled[0]["id"]})
        view4 = call("GET", f"/image/batch-edit/manifest?jobID={job1}")
        it4 = next(i for i in view4["items"] if i["id"] == cancelled[0]["id"])
        ok("I-23 clear override back to batch", cleared.get("ok") is True
           and it4.get("effectiveSource") == "batch" and it4.get("override") is False, (cleared, it4))
        call("POST", "/image/batch-edit/override", {
            "jobID": job1, "itemID": cancelled[0]["id"],
            "operation": {"format": "jpeg", "quality": 0.5, "longEdge": 120}})
        # plant an invalid override directly in the manifest for the runtime invalid-override test
        raw_mf = json.loads(mf.read_text())
        target_invalid = cancelled[1]["id"]
        for it in raw_mf["items"]:
            if it["id"] == target_invalid:
                it["override"] = {"format": "jpeg", "quality": 0.5, "cutout": True}
        mf.write_text(json.dumps(raw_mf))
        resume = call("POST", "/image/batch-edit/resume", {"jobID": job1})
        job2 = resume.get("jobID") or ""
        if job2:
            job_ids.append(job2)
        ok("I-23 resume starts job for cancelled items only", resume.get("ok") is True
           and bool(job2) and job2 != job1 and resume.get("retryOf") == job1
           and resume.get("resumed") == 2 and resume.get("kept") == 1, resume)
        wait_until(lambda: next((j for j in call("GET", "/jobs?limit=50").get("jobs") or []
                                 if j.get("id") == job2), {}).get("state"),
                   lambda s: s in ("done", "failed"), timeout=40)
        view5 = call("GET", f"/image/batch-edit/manifest?jobID={job1}")
        items5 = {i["id"]: i for i in view5.get("items") or []}
        c0 = items5.get(cancelled[0]["id"], {})
        c1 = items5.get(target_invalid, {})
        ok("I-23 override format applied on resume (jpeg output)",
           c0.get("state") == "done" and str(c0.get("output") or "").endswith(".jpeg"), c0)
        ok("I-23 invalid override fails item with invalid-override zero output",
           c1.get("state") == "failed" and c1.get("errorCode") == "invalid-override"
           and not (folder / "Edited" / str(c1.get("output") or "x")).exists()
           and c1.get("invalidOverrideCode") == "invalid-cutout-format", c1)
        ok("I-23 done output untouched by resume (sha/mtime same)",
           sha(done_out) == done_sha and os.path.getmtime(done_out) == done_mtime)
        ok("I-23 source images unchanged", all(sha(folder / n) == h for n, h in src_sha.items()))
        again = call("POST", "/image/batch-edit/resume", {"jobID": job1})
        ok("I-23 resume with no remaining rejected", again.get("ok") is False
           and again.get("code") == "no-remaining-items", again)
        # v1 manifest compat: strip override + version, manifest reloads
        v1 = json.loads(mf.read_text())
        v1["version"] = 1
        for it in v1["items"]:
            it.pop("override", None)
        mf.write_text(json.dumps(v1))
        view_v1 = call("GET", f"/image/batch-edit/manifest?jobID={job1}")
        ok("I-23 v1 manifest still readable", view_v1.get("ok") is True
           and view_v1.get("version") == 2 and len(view_v1.get("items") or []) == 3, view_v1)
        unknown = call("POST", "/image/batch-edit/override", {
            "jobID": str(uuid.uuid4()), "itemID": str(uuid.uuid4()),
            "operation": {"format": "jpeg", "quality": 0.5}})
        ok("I-23 unknown job stable error", unknown.get("ok") is False
           and unknown.get("code") == "invalid-job", unknown)
        seeded = call("POST", "/diag/jobs/seed", {"title": f"v0952-other-{tag}", "kind": "office"})
        seeded_id = seeded.get("id") if isinstance(seeded, dict) else None
        not_batch = call("POST", "/image/batch-edit/override", {
            "jobID": seeded_id, "itemID": str(uuid.uuid4()),
            "operation": {"format": "jpeg", "quality": 0.5}})
        ok("I-23 non-batch job rejected", not_batch.get("ok") is False
           and not_batch.get("code") == "not-image-batch", not_batch)
    finally:
        call("POST", "/diag/image-batch-edit/hold", {"clear": True})
        shutil.rmtree(folder, ignore_errors=True)


# ---------------------------------------------------------------------------
# O-25 XLSX delete worksheet reference rewrite
# ---------------------------------------------------------------------------

XLSX_MAIN_NS = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"


def write_xlsx(path, sheets, *, defined_names="", parts=None, sheet_protection=None):
    """sheets: list of (name, cell_xml[, extra_sheet_xml])."""
    names = [s[0] for s in sheets]
    wb_sheets = "".join(
        f'<sheet name="{name}" sheetId="{i + 1}" r:id="rId{i + 1}"/>'
        for i, name in enumerate(names))
    defined = f"<definedNames>{defined_names}</definedNames>" if defined_names else ""
    workbook = (f'<?xml version="1.0" encoding="UTF-8"?><workbook xmlns="{XLSX_MAIN_NS}" '
                'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
                f'<sheets>{wb_sheets}</sheets>{defined}</workbook>')
    rels = ('<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            + "".join(f'<Relationship Id="rId{i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet{i + 1}.xml"/>'
                      for i in range(len(sheets))) + '</Relationships>')
    overrides = "".join(
        f'<Override PartName="/xl/worksheets/sheet{i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        for i in range(len(sheets)))
    types = ('<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
             '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
             '<Default Extension="xml" ContentType="application/xml"/>'
             '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
             f'{overrides}</Types>')
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", types)
        z.writestr("_rels/.rels", '<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>')
        z.writestr("xl/workbook.xml", workbook)
        z.writestr("xl/_rels/workbook.xml.rels", rels)
        for i, sheet in enumerate(sheets):
            extra = sheet[2] if len(sheet) > 2 else ""
            if sheet_protection and i == sheet_protection[0]:
                extra = '<sheetProtection sheet="1" objects="1"/>' + extra
            xml = (f'<?xml version="1.0" encoding="UTF-8"?><worksheet xmlns="{XLSX_MAIN_NS}">'
                   f'{extra}<sheetData><row r="1">{sheet[1]}</row></sheetData></worksheet>')
            z.writestr(f"xl/worksheets/sheet{i + 1}.xml", xml)
        for name, content in (parts or {}).items():
            z.writestr(name, content)


def area_xlsx_sheet_delete_rewrite():
    work = pathlib.Path(tempfile.mkdtemp(prefix="v0952-xlsx-"))
    try:
        book = work / "book.xlsx"
        write_xlsx(book, [
            ("RawData", '<c r="A1"><v>10</v></c>'),
            ("Raw Data", '<c r="A1"><v>2</v></c>'),
            ("Summary", '<c r="A1"><f>RawData!A1+1</f><v>11</v></c>'
                        '<c r="B1"><f>SUM(RawData!A1:B2)</f><v>10</v></c>'
                        '<c r="C1"><f>"RawData!A1"&amp;RawData!B2</f><v>x</v></c>'
                        '<c r="D1"><f>\'Raw Data\'!A1</f><v>2</v></c>'),
        ], defined_names='<definedName name="Total">RawData!A1</definedName>')
        before = book.read_bytes()
        prev = call("POST", "/documents/spreadsheet/sheet-op", {
            "path": str(book), "op": "delete-preview", "sheet": 1})
        ok("O-25 delete-preview read-only stats", prev.get("ok") is True
           and prev.get("referenceCount", 0) >= 3
           and not prev.get("unsupported")
           and any("sheet3" in p for p in (prev.get("referencingParts") or [])), prev)
        ok("O-25 delete-preview zero-write", book.read_bytes() == before)
        no_confirm = call("POST", "/documents/spreadsheet/sheet-op", {
            "path": str(book), "op": "delete", "sheet": 1, "rewriteReferences": True})
        ok("O-25 delete requires confirm", no_confirm.get("ok") is False
           and no_confirm.get("code") == "confirm-required", no_confirm)
        legacy = call("POST", "/documents/spreadsheet/sheet-op", {
            "path": str(book), "op": "delete", "sheet": 1, "confirm": True})
        ok("O-25 legacy delete without rewrite still refuses references",
           legacy.get("ok") is False and legacy.get("code") == "formula-reference"
           and book.read_bytes() == before, legacy)
        rewrite = call("POST", "/documents/spreadsheet/sheet-op", {
            "path": str(book), "op": "delete", "sheet": 1, "confirm": True,
            "rewriteReferences": True})
        stats = rewrite.get("formulaRewrite") or {}
        ok("O-25 delete + rewriteReferences succeeds", rewrite.get("ok") is True
           and len(rewrite.get("sheets") or []) == 2 and stats.get("rewrittenReferences", 0) >= 4
           and book.read_bytes() != before, rewrite)
        test = subprocess.run(["/usr/bin/unzip", "-t", "-q", str(book)], capture_output=True)
        ok("O-25 rewritten workbook passes unzip -t", test.returncode == 0)
        with zipfile.ZipFile(book) as z:
            wb_xml = z.read("xl/workbook.xml").decode()
            s_xml = z.read("xl/worksheets/sheet3.xml").decode() if "xl/worksheets/sheet3.xml" in z.namelist() else ""
            all_names = z.namelist()
        ok("O-25 Summary formulas rewritten to #REF!",
           "#REF!+1" in s_xml and "SUM(#REF!)" in s_xml
           and "\"RawData!A1\"&amp;#REF!" in s_xml
           and "'Raw Data'!A1" in s_xml, s_xml[:700])
        ok("O-25 definedName rewritten and sheet removed",
           "#REF!" in wb_xml and "RawData!A1" not in wb_xml
           and not any(n == "xl/worksheets/sheet1.xml" for n in all_names), wb_xml[:500])
        backups = call("POST", "/documents/backups", {"path": str(book)})
        ok("O-25 backup kept on in-place rewrite", backups.get("ok") is True
           and backups.get("backupAvailable") is True
           and backups.get("backupValid") is True, backups)

        # quoted sheet name deletion
        quoted = work / "quoted.xlsx"
        write_xlsx(quoted, [
            ("Raw Data", '<c r="A1"><v>1</v></c>'),
            ("Summary", '<c r="A1"><f>\'Raw Data\'!A1*2</f><v>2</v></c>'),
        ])
        qres = call("POST", "/documents/spreadsheet/sheet-op", {
            "path": str(quoted), "op": "delete", "sheet": 1, "confirm": True,
            "rewriteReferences": True})
        with zipfile.ZipFile(quoted) as z:
            qxml = z.read("xl/worksheets/sheet2.xml").decode() if qres.get("ok") else ""
        ok("O-25 quoted sheet name rewritten", qres.get("ok") is True and "#REF!*2" in qxml, (qres, qxml[:300]))

        # chart carrier -> fail closed, zero write
        chart_book = work / "chart.xlsx"
        chart_xml = ('<?xml version="1.0" encoding="UTF-8"?><chartSpace xmlns="http://schemas.openxmlformats.org/drawingml/2006/chart">'
                     '<chart><plotArea><barChart><ser><val><numRef><f>RawData!$A$1:$A$3</f></numRef></val></ser></barChart></plotArea></chart></chartSpace>')
        write_xlsx(chart_book, [
            ("RawData", '<c r="A1"><v>1</v></c>'),
            ("Summary", '<c r="A1"><v>2</v></c>'),
        ], parts={"xl/charts/chart1.xml": chart_xml})
        cb = chart_book.read_bytes()
        cprev = call("POST", "/documents/spreadsheet/sheet-op", {
            "path": str(chart_book), "op": "delete-preview", "sheet": 1})
        ok("O-25 chart preview flags unsupported", cprev.get("ok") is True
           and bool(cprev.get("unsupported")), cprev)
        cdel = call("POST", "/documents/spreadsheet/sheet-op", {
            "path": str(chart_book), "op": "delete", "sheet": 1, "confirm": True,
            "rewriteReferences": True})
        ok("O-25 chart reference fails closed zero-write", cdel.get("ok") is False
           and cdel.get("code") == "formula-unsupported"
           and chart_book.read_bytes() == cb, cdel)

        # protected sheet -> sheet-protected zero write
        prot = work / "prot.xlsx"
        write_xlsx(prot, [
            ("RawData", '<c r="A1"><v>1</v></c>'),
            ("Summary", '<c r="A1"><v>2</v></c>'),
        ], sheet_protection=(0,))
        pb = prot.read_bytes()
        pdel = call("POST", "/documents/spreadsheet/sheet-op", {
            "path": str(prot), "op": "delete", "sheet": 1, "confirm": True,
            "rewriteReferences": True})
        ok("O-25 protected sheet delete rejected zero-write", pdel.get("ok") is False
           and pdel.get("code") == "sheet-protected" and prot.read_bytes() == pb, pdel)

        # last sheet / invalid index / table formula / outPath
        single = work / "single.xlsx"
        write_xlsx(single, [("Only", '<c r="A1"><v>1</v></c>')])
        last = call("POST", "/documents/spreadsheet/sheet-op", {
            "path": str(single), "op": "delete", "sheet": 1, "confirm": True})
        ok("O-25 last sheet rejected", last.get("ok") is False
           and last.get("code") == "last-sheet", last)
        badidx = call("POST", "/documents/spreadsheet/sheet-op", {
            "path": str(single), "op": "delete-preview", "sheet": 9})
        ok("O-25 invalid index rejected", badidx.get("ok") is False
           and badidx.get("code") == "invalid-index", badidx)
        table_book = work / "table.xlsx"
        table_xml = ('<?xml version="1.0" encoding="UTF-8"?><table xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" id="1" name="T1">'
                     '<tableColumns count="1"><tableColumn id="1" name="x"><calculatedColumnFormula>RawData!A1</calculatedColumnFormula></tableColumn></tableColumns></table>')
        write_xlsx(table_book, [
            ("RawData", '<c r="A1"><v>1</v></c>'),
            ("Summary", '<c r="A1"><v>2</v></c>'),
        ], parts={"xl/tables/table1.xml": table_xml})
        tprev = call("POST", "/documents/spreadsheet/sheet-op", {
            "path": str(table_book), "op": "delete-preview", "sheet": 1})
        tdel = call("POST", "/documents/spreadsheet/sheet-op", {
            "path": str(table_book), "op": "delete", "sheet": 1, "confirm": True,
            "rewriteReferences": True})
        with zipfile.ZipFile(table_book) as z:
            txml = z.read("xl/tables/table1.xml").decode() if tdel.get("ok") else ""
        ok("O-25 table formula rewritten", tprev.get("ok") is True
           and tprev.get("referenceCount", 0) >= 1
           and tdel.get("ok") is True and "#REF!" in txml
           and "RawData!A1" not in txml, (tprev, tdel, txml[:300]))
        out = work / "out.xlsx"
        ores = call("POST", "/documents/spreadsheet/sheet-op", {
            "path": str(single), "op": "add", "name": "Two", "outPath": str(out)})
        ok("O-25 outPath write still works", ores.get("ok") is True and out.is_file(), ores)
    finally:
        shutil.rmtree(work, ignore_errors=True)


# ---------------------------------------------------------------------------
# P-24 Promotion account health persistence
# ---------------------------------------------------------------------------

class _HealthFixture(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        body = b"<!doctype html><title>Health</title><div id='account'>me</div>"
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def area_promotion_account_health():
    tag = uuid.uuid4().hex[:6]
    accounts = []
    adapter = None
    work = pathlib.Path(tempfile.mkdtemp(prefix="v0952-health-"))
    data_dir = pathlib.Path(instance_data_dir() or "")
    health_file = data_dir / "Promotion" / "account-health.json"
    try:
        call("POST", "/promotion/accounts/health/clear", {"confirm": True})
        a = call("POST", "/promotion/account", {"platform": "V2EX", "handle": f"v0952-a-{tag}"})
        b = call("POST", "/promotion/account", {"platform": "V2EX", "handle": f"v0952-b-{tag}"})
        id_a = (a.get("account") or {}).get("id")
        id_b = (b.get("account") or {}).get("id")
        accounts = [x for x in (id_a, id_b) if x]
        ok("P-24 create two accounts", a.get("ok") is True and b.get("ok") is True
           and len(accounts) == 2 and id_a != id_b, (a, b))
        host = "www.v2ex.com"
        chk_a = call("POST", "/promotion/accounts/health/check", {"accountID": id_a, "host": host})
        rec_a = chk_a.get("record") or {}
        ok("P-24 check persists metadata record", chk_a.get("ok") is True
           and rec_a.get("accountID") == id_a and rec_a.get("host") == host
           and rec_a.get("state") == "adapterMissing" and "detail" in rec_a, chk_a)
        listed = call("GET", "/promotion/accounts/health")
        recs = listed.get("records") or []
        ok("P-24 GET health returns persisted record", listed.get("ok") is True
           and listed.get("count") == 1 and len(recs) == 1
           and recs[0].get("accountID") == id_a and recs[0].get("stale") is False, listed)
        allowed = {"accountID", "host", "state", "detail", "code", "contextMode",
                   "bindingHashPrefix", "checkedAt", "stale"}
        ok("P-24 health payload whitelist only (no secrets)", set(recs[0].keys()) <= allowed
           and not any(k in json.dumps(listed) for k in ("cookie", "token", "containerID", "password")), recs[0])
        chk_b = call("POST", "/promotion/accounts/health/check", {"accountID": id_b, "host": host})
        listed2 = call("GET", "/promotion/accounts/health")
        ok("P-24 same host two accounts coexist", chk_b.get("ok") is True
           and listed2.get("count") == 2
           and {r.get("accountID") for r in listed2.get("records") or []} == {id_a, id_b}, listed2)
        chk_a2 = call("POST", "/promotion/accounts/health/check", {"accountID": id_a, "host": host})
        listed3 = call("GET", "/promotion/accounts/health")
        ok("P-24 re-check merges same account+host", chk_a2.get("ok") is True
           and listed3.get("count") == 2, listed3)

        # disabled adapter -> adapterDisabled without network
        adapter = f"v0952-health-{tag}"
        seed = work / "adapter.json"
        seed.write_text(json.dumps({
            "format": "desire/adapter-1", "name": adapter, "version": 1,
            "hosts": [host], "pathPrefixes": ["/"], "notes": "",
            "protocolBody": {"views": {}, "signals": {}, "actions": []},
        }))
        call("POST", "/dpp/adapters/import", {"path": str(seed)})
        call("POST", "/dpp/adapters/toggle", {"name": adapter, "enabled": False})
        chk_dis = call("POST", "/promotion/accounts/health/check", {"accountID": id_b, "host": host})
        ok("P-24 disabled adapter yields adapterDisabled", chk_dis.get("ok") is True
           and (chk_dis.get("record") or {}).get("state") == "adapterDisabled", chk_dis)
        call("POST", "/dpp/adapters/toggle", {"name": adapter, "enabled": True})
        chk_nosig = call("POST", "/promotion/accounts/health/check", {"accountID": id_b, "host": host})
        ok("P-24 enabled no-signal adapter yields noSignal",
           chk_nosig.get("ok") is True
           and (chk_nosig.get("record") or {}).get("state") == "noSignal", chk_nosig)
        call("POST", "/dpp/adapters/remove", {"name": adapter})
        adapter = None

        bad_missing = call("POST", "/promotion/accounts/health/check", {"accountID": str(uuid.uuid4()), "host": host})
        ok("P-24 unknown account rejected", bad_missing.get("ok") is False
           and bad_missing.get("code") == "no-such-account", bad_missing)
        bad_input = call("POST", "/promotion/accounts/health/check", {"accountID": "nope", "host": host})
        ok("P-24 invalid accountID rejected", bad_input.get("ok") is False
           and bad_input.get("code") == "invalid-input", bad_input)
        bad_host = call("POST", "/promotion/accounts/health/check", {"accountID": id_a, "host": "nohost.invalid"})
        ok("P-24 unknown host rejected", bad_host.get("ok") is False
           and bad_host.get("code") == "invalid-input", bad_host)
        no_conf = call("POST", "/promotion/accounts/health/clear", {})
        ok("P-24 clear requires confirm", no_conf.get("ok") is False
           and no_conf.get("code") == "confirm-required", no_conf)
        ok("P-24 health file exists on disk", health_file.is_file(), str(health_file))
        if health_file.is_file():
            raw = json.loads(health_file.read_text())
            ok("P-24 health file schema + whitelist records",
               raw.get("schema") == "desire-promotion-account-health/1"
               and isinstance(raw.get("records"), list) and len(raw.get("records")) >= 1
               and not any(k in health_file.read_text() for k in ("cookie", "Cookie", "token")), raw)
            # stale edge is covered by harness Core; in-memory store is authoritative here.
        clear_a = call("POST", "/promotion/accounts/health/clear", {"confirm": True, "account": id_a})
        listed4 = call("GET", "/promotion/accounts/health")
        ok("P-24 clear one account", clear_a.get("ok") is True
           and clear_a.get("cleared") == 1
           and [r.get("accountID") for r in listed4.get("records") or []] == [id_b], (clear_a, listed4))
        rm = call("POST", "/promotion/account/remove", {"id": id_b})
        listed5 = call("GET", "/promotion/accounts/health")
        ok("P-24 deleting account removes its health record", rm.get("ok") is True
           and listed5.get("count") == 0, (rm, listed5))
        accounts = [id_a]
        clear_all = call("POST", "/promotion/accounts/health/clear", {"confirm": True})
        ok("P-24 clear all confirm", clear_all.get("ok") is True
           and call("GET", "/promotion/accounts/health").get("count") == 0, clear_all)
    finally:
        if adapter:
            try:
                call("POST", "/dpp/adapters/remove", {"name": adapter})
            except Exception:
                pass
        for aid in accounts:
            try:
                call("POST", "/promotion/account/remove", {"id": aid})
            except Exception:
                pass
        try:
            call("POST", "/promotion/accounts/health/clear", {"confirm": True})
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)


AREAS = {
    "reading-list-migration": area_reading_list_migration,
    "skill-toggle": area_skill_toggle,
    "dpp-studio-draft-library": area_dpp_studio_draft_library,
    "task-edit": area_task_edit,
    "video-draft-isolation": area_video_draft_isolation,
    "image-batch-overrides": area_image_batch_overrides,
    "xlsx-sheet-delete-rewrite": area_xlsx_sheet_delete_rewrite,
    "promotion-account-health": area_promotion_account_health,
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
    print(f"\nv0.9.52 E2E ({','.join(only) or 'all'}): {len(checks)-len(failed)}/{len(checks)} 通过")
    for l in failed:
        print("  ✗", l)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
