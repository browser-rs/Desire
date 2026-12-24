#!/usr/bin/env python3
"""v0.9.53 八项定向 E2E（封闭实例 + 桥；不占前台/不联网真实服务）。

用法：python3 tests/v0953-e2e.py --only <area>
areas: bookmark-portable / memory-json-backup / dpp-signed-export / task-portable /
       video-export-queue / image-batch-presets / xlsx-print-setup /
       promotion-metrics-diff-undo
"""
import hashlib
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
import uuid
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import (dev_bundle, guard_single_dev_instance,  # noqa: E402
                       instance_data_dir, launch_dev_instance, quit_dev_instance, state)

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


def restart_instance():
    """Graceful quit + relaunch on the same dataDir (self-restarting areas)."""
    data_dir = instance_data_dir()
    bundle = dev_bundle()
    if not data_dir or not bundle:
        return False
    if not quit_dev_instance():
        return False
    return launch_dev_instance(bundle, data_dir, wait=60) is not None


def snapshot_ok(name):
    res = call("GET", f"/panel/snapshot?name={name}")
    path = res.get("path") or ""
    p = pathlib.Path(path)
    blob = p.read_bytes() if p.is_file() else b""
    return res, blob.startswith(b"\x89PNG\r\n\x1a\n") and len(blob) > 1000


# ---------------------------------------------------------------------------
# B-26 Bookmark portable export/import fidelity
# ---------------------------------------------------------------------------

def area_bookmark_portable():
    work = pathlib.Path(tempfile.mkdtemp(prefix="v0953-bm-"))
    tag = uuid.uuid4().hex[:8]
    url_new = f"https://example.com/{tag}/fresh"
    url_conflict = f"https://example.com/{tag}/conflict"
    url_dup = f"https://example.com/{tag}/dup"
    try:
        # Seed: one existing bookmark that will conflict (tags differ) and one duplicate.
        call("POST", "/bookmarks/add", {"title": "Old Title", "url": url_conflict})
        call("POST", "/bookmarks/add", {"title": "Dup", "url": url_dup})
        tree = call("GET", "/bookmarks?tree=1").get("tree") or []
        def find_leaf(nodes, url):
            for node in nodes or []:
                if node.get("url") == url:
                    return node
                hit = find_leaf(node.get("children") or [], url)
                if hit:
                    return hit
            return None
        conflict_node = find_leaf(tree, url_conflict)
        ok("B-26 seed bookmarks present", conflict_node is not None, tree)
        # Give the existing conflict bookmark a tag via update so merge unions tags.
        if conflict_node:
            call("POST", "/bookmarks/update", {"id": conflict_node["id"], "tags": ["old"]})

        # Export JSON/CSV/HTML via portable endpoints.
        pjson = work / "bookmarks.json"
        exp_json = call("POST", "/bookmarks/export", {"path": str(pjson), "format": "json"})
        ok("B-26 export JSON ok with counts", exp_json.get("ok") is True
           and exp_json.get("format") == "json" and pjson.is_file()
           and pjson.stat().st_size > 0, exp_json)
        raw = json.loads(pjson.read_text()) if pjson.is_file() else {}
        ok("B-26 JSON schema + whitelist + checksum",
           raw.get("schema") == "desire-bookmarks/1"
           and isinstance(raw.get("bookmarks"), list)
           and len(raw.get("checksum") or "") == 64
           and not any(k in pjson.read_text() for k in ("cachedFile", "progressAt")), raw.get("schema"))
        item = next((b for b in raw.get("bookmarks", []) if b.get("url") == url_conflict), {})
        ok("B-26 JSON keeps existing tags", item.get("tags") == ["old"], item)
        phtml = work / "bookmarks.html"
        exp_html = call("POST", "/bookmarks/export", {"path": str(phtml), "format": "html"})
        html_text = phtml.read_text() if phtml.is_file() else ""
        ok("B-26 export HTML has TAGS + ADD_DATE", exp_html.get("ok") is True
           and "ADD_DATE=" in html_text and "TAGS=" in html_text, exp_html)
        pcsv = work / "bookmarks.csv"
        exp_csv = call("POST", "/bookmarks/export", {"path": str(pcsv), "format": "csv"})
        csv_text = pcsv.read_text() if pcsv.is_file() else ""
        ok("B-26 export CSV 5 columns", exp_csv.get("ok") is True
           and csv_text.startswith("title,url,folder,added,tags"), exp_csv)

        # Overwrite protection.
        again = call("POST", "/bookmarks/export", {"path": str(pjson), "format": "json"})
        ok("B-26 export refuses overwrite without overwrite=true",
           again.get("ok") is False and again.get("code") == "file-exists", again)

        # Build a portable JSON pack with: new, conflict (different tags/title), duplicate, invalid.
        new_uri = url_new
        pack = {
            "schema": "desire-bookmarks/1",
            "exportedAt": "2026-12-25T00:00:00Z",
            "appVersion": "0.9.53",
            "count": 4,
            "bookmarks": [
                {"title": "Fresh", "url": new_uri, "folder": ["Work", "Tools"],
                 "tags": ["rust", "docs"], "added": "2026-01-02T03:04:05Z"},
                {"title": "New Title", "url": url_conflict, "folder": [],
                 "tags": ["fresh", "old"], "added": "2026-01-02T03:04:05Z"},
                {"title": "Dup", "url": url_dup, "folder": [], "tags": []},
                {"title": "Bad", "url": "", "folder": [], "tags": []},
            ],
        }
        # Compute checksum matching Core: SHA-256(canonical sortedKeys entries) where Entry uses
        # [title,url,folder,tags,added]? Core Entry CodingKeys are title,url,folder,tags,added with
        # ISO8601 dates; Python-side canonical mirrors JSONEncoder sortedKeys + iso8601.
        entries_canon = []
        for b in pack["bookmarks"]:
            row = {"title": b["title"], "url": b["url"], "folder": b["folder"],
                   "tags": b["tags"]}
            if b.get("added") is not None:
                row["added"] = b["added"]
            entries_canon.append(row)
        canon = json.dumps(entries_canon, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
        pack["checksum"] = hashlib.sha256(canon.encode("utf-8")).hexdigest()
        pplan = work / "incoming.json"
        pplan.write_text(json.dumps(pack))

        prev = call("POST", "/bookmarks/import/preview", {"path": str(pplan)})
        counts = prev.get("counts") or {}
        ok("B-26 preview classifies new/conflict/duplicate/invalid", prev.get("ok") is True
           and counts.get("new") == 1 and counts.get("conflict") == 1
           and counts.get("duplicate") == 1 and counts.get("invalid") == 1, prev)
        conf_row = next((e for e in prev.get("entries") or [] if e.get("url") == url_conflict), {})
        ok("B-26 conflict row reports differences",
           conf_row.get("status") == "conflict"
           and ("title" in (conf_row.get("differences") or []))
           and ("tags" in (conf_row.get("differences") or [])), conf_row)
        plan_id = prev.get("planID") or ""
        plan_hash = prev.get("planHash") or ""

        # confirm required / wrong hash / merge on non-conflict rejected.
        no_confirm = call("POST", "/bookmarks/import/apply",
                          {"planID": plan_id, "planHash": plan_hash})
        ok("B-26 apply requires confirm", no_confirm.get("ok") is False
           and no_confirm.get("code") == "confirm-required", no_confirm)
        bad_hash = call("POST", "/bookmarks/import/apply",
                        {"planID": plan_id, "planHash": "deadbeef", "confirm": True})
        ok("B-26 apply stale plan hash rejected", bad_hash.get("ok") is False
           and bad_hash.get("code") == "stale-plan", bad_hash)
        bad_res = call("POST", "/bookmarks/import/apply",
                       {"planID": plan_id, "planHash": plan_hash, "confirm": True,
                        "resolutions": [{"index": 0, "action": "merge"}]})
        ok("B-26 merge on non-conflict row rejected", bad_res.get("ok") is False
           and bad_res.get("code") == "invalid-resolution", bad_res)

        # Apply with conflict row -> merge (index 1).
        applied = call("POST", "/bookmarks/import/apply", {
            "planID": plan_id, "planHash": plan_hash, "confirm": True,
            "resolutions": [{"index": 1, "action": "merge"}]})
        ok("B-26 apply adds new + merges conflict", applied.get("ok") is True
           and applied.get("added") == 1 and applied.get("merged") == 1
           and applied.get("skipped") == 1 and applied.get("undoAvailable") is True, applied)
        tree2 = call("GET", "/bookmarks?tree=1").get("tree") or []
        fresh = find_leaf(tree2, new_uri)
        merged = find_leaf(tree2, url_conflict)
        ok("B-26 new bookmark created in nested folder",
           fresh is not None and fresh.get("title") == "Fresh", fresh)
        # merged tags are not visible in tree payload if not included; check /bookmarks entries + update path?
        # tree node payload includes id/title/url; verify id preserved for merge.
        ok("B-26 merge preserves existing bookmark id", merged is not None
           and merged.get("id") == (conflict_node or {}).get("id"), merged)

        undo = call("POST", "/bookmarks/import/undo", {})
        ok("B-26 undo restores previous tree", undo.get("ok") is True, undo)
        tree3 = call("GET", "/bookmarks?tree=1").get("tree") or []
        ok("B-26 after undo new bookmark gone", find_leaf(tree3, new_uri) is None)

        # HTML import with ADD_DATE parse + folder roundtrip.
        html_file = work / "legacy.html"
        html_file.write_text(
            "<!DOCTYPE NETSCAPE-Bookmark-file-1>\n<DL><p>\n"
            f'<DT><A HREF="{url_new}?html" TAGS="a,b" ADD_DATE="1600000000">From HTML</A>\n'
            "</DL><p>\n")
        pprev = call("POST", "/bookmarks/import/preview", {"path": str(html_file)})
        hrow = next((e for e in pprev.get("entries") or [] if "html" in (e.get("url") or "")), {})
        ok("B-26 HTML preview parses tags + ADD_DATE", pprev.get("ok") is True
           and hrow.get("status") == "new"
           and (hrow.get("tags") or []) == ["a", "b"]
           and isinstance(hrow.get("added"), str), hrow)

        # Bad checksum rejected.
        bad = dict(pack)
        bad["bookmarks"] = [dict(pack["bookmarks"][0], title="Tampered")] + pack["bookmarks"][1:]
        bad["count"] = 4
        pbad = work / "tampered.json"
        pbad.write_text(json.dumps(bad))
        bprev = call("POST", "/bookmarks/import/preview", {"path": str(pbad)})
        ok("B-26 tampered checksum rejected", bprev.get("ok") is False
           and bprev.get("code") == "checksum-mismatch", bprev)

        # Missing path / not found.
        nf = call("POST", "/bookmarks/import/preview", {"path": str(work / "missing.json")})
        ok("B-26 missing file rejected", nf.get("ok") is False
           and nf.get("code") in ("path-invalid", "invalid-input"), nf)
    finally:
        for url in (url_new, url_conflict, url_dup):
            try:
                call("POST", "/bookmarks/remove", {"url": url})
            except Exception:
                pass
        shutil.rmtree(work, ignore_errors=True)


# ---------------------------------------------------------------------------
# A-24 Memory JSON backup round-trip
# ---------------------------------------------------------------------------

def area_memory_json_backup():
    work = pathlib.Path(tempfile.mkdtemp(prefix="v0953-mem-"))
    tag = "a24" + uuid.uuid4().hex[:10]
    added_ids = []
    try:
        # Inline JSON export shape.
        exp = call("GET", "/memory/export?format=json&inline=1")
        ok("A-24 inline JSON export ok", exp.get("ok") is True
           and exp.get("format") == "json"
           and exp.get("schema") == "desire-memory/1"
           and isinstance(exp.get("json"), str), exp)
        raw = json.loads(exp.get("json") or "{}")
        ok("A-24 export has profile/facts/checksum/count", raw.get("schema") == "desire-memory/1"
           and isinstance(raw.get("facts"), list)
           and len(raw.get("checksum") or "") == 64
           and raw.get("count") == len(raw.get("facts") or [])
           and isinstance(raw.get("profile"), dict), list(raw.keys()))
        ok("A-24 export whitelist excludes usage/sourceConversationID",
           "usageCount" not in (exp.get("json") or "")
           and "sourceConversationID" not in (exp.get("json") or ""))

        # Seed a fact with pinned/category/scope/source via bridge.
        fact_content = f"prefers dark tea {tag}"
        add = call("POST", "/memory/facts/add", {
            "content": fact_content, "category": "preference", "scope": "docs.example.com",
            "source": "chat", "origin": "user"})
        facts_now = call("GET", "/memory").get("facts") or []
        seed = next((f for f in facts_now if f.get("content") == fact_content), None)
        if seed:
            added_ids.append(seed.get("id"))
        ok("A-24 seed fact added", seed is not None, add)

        # Export JSON backup -> preview via path.
        pnew = work / "memory.backup.json"
        exp2 = call("GET", "/memory/export?format=json&inline=1")
        pnew.write_text(exp2.get("json") or "{}")
        prev = call("POST", "/memory/import/preview", {"path": str(pnew)})
        ok("A-24 JSON backup preview recognized as json-v1",
           prev.get("ok") is True and prev.get("sourceFormat") == "json-v1"
           and prev.get("schema") == "desire-memory/1"
           and (prev.get("counts") or {}).get("duplicate", 0) >= 1, prev)

        # Build a portable JSON with a new fact (pinned) and a legacy array/object form.
        new_content = f"new JSON imported fact {tag}"
        pack = json.loads(pnew.read_text())
        pack["facts"].append({
            "content": new_content, "category": "habit", "pinned": True,
            "scope": "global", "source": "weekly notes",
            "createdAt": "2026-12-20T00:00:00Z",
        })
        pack["count"] = len(pack["facts"])
        canon_facts = []
        for f in pack["facts"]:
            entry = {"content": f.get("content", ""),
                     "category": f.get("category", "fact"),
                     "pinned": bool(f.get("pinned", False)),
                     "scope": f.get("scope", "global")}
            if f.get("source") is not None:
                entry["source"] = f["source"]
            if f.get("createdAt") is not None:
                entry["createdAt"] = f["createdAt"]
            canon_facts.append(entry)
        canon = json.dumps(canon_facts, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
        pack["checksum"] = hashlib.sha256(canon.encode("utf-8")).hexdigest()
        pin = work / "memory.updated.json"
        pin.write_text(json.dumps(pack))

        prev2 = call("POST", "/memory/import/preview", {"path": str(pin)})
        ok("A-24 updated JSON preview classifies new pinned fact",
           prev2.get("ok") is True and (prev2.get("counts") or {}).get("new") == 1,
           prev2.get("counts"))
        plan_id = prev2.get("planID") or ""
        plan_hash = prev2.get("planHash") or ""
        no_confirm = call("POST", "/memory/import/apply",
                          {"planID": plan_id, "planHash": plan_hash})
        ok("A-24 apply needs confirm", no_confirm.get("ok") is False
           and no_confirm.get("code") == "confirm-required", no_confirm)
        applied = call("POST", "/memory/import/apply",
                       {"planID": plan_id, "planHash": plan_hash, "confirm": True})
        ok("A-24 apply imports JSON fact", applied.get("ok") is True
           and applied.get("addedCount") == 1 and applied.get("undoAvailable") is True, applied)
        now_facts = call("GET", "/memory").get("facts") or []
        imported = next((f for f in now_facts if f.get("content") == new_content), None)
        if imported:
            added_ids.append(imported.get("id"))
        ok("A-24 imported fact keeps pinned/category/scope/source/origin=import",
           imported is not None and imported.get("pinned") is True
           and imported.get("category") == "habit"
           and imported.get("scope") == "global"
           and imported.get("source") == "weekly notes"
           and imported.get("origin") == "import", imported)
        undo = call("POST", "/memory/import/undo", {"confirm": True})
        ok("A-24 undo removes imported fact", undo.get("ok") is True
           and undo.get("removed") == 1, undo)
        after_undo = call("GET", "/memory").get("facts") or []
        ok("A-24 fact gone after undo",
           not any(f.get("content") == new_content for f in after_undo))

        # Legacy object & top-level array shapes.
        legacy_obj = work / "legacy-object.json"
        legacy_obj.write_text(json.dumps({
            "profile": {"name": "Old"},
            "facts": [{"content": f"legacy object fact {tag}", "category": "fact",
                       "pinned": False, "scope": "global"}],
            "exportedAt": "2026-12-24T00:00:00Z"}))
        lo = call("POST", "/memory/import/preview", {"path": str(legacy_obj)})
        ok("A-24 legacy object preview", lo.get("ok") is True
           and lo.get("sourceFormat") == "legacy-object"
           and (lo.get("counts") or {}).get("new") == 1, lo)
        legacy_arr = work / "legacy-array.json"
        legacy_arr.write_text(json.dumps([
            {"content": f"legacy array fact {tag}", "category": "fact", "scope": "global"}]))
        la = call("POST", "/memory/import/preview", {"path": str(legacy_arr)})
        ok("A-24 legacy array preview", la.get("ok") is True
           and la.get("sourceFormat") == "legacy-array"
           and (la.get("counts") or {}).get("new") == 1, la)
        # Apply legacy array via preview/apply so undo restores clean state.
        if la.get("ok"):
            la_apply = call("POST", "/memory/import/apply", {
                "planID": la.get("planID"), "planHash": la.get("planHash"), "confirm": True})
            ok("A-24 legacy array apply", la_apply.get("ok") is True
               and la_apply.get("addedCount") == 1, la_apply)
            la_undo = call("POST", "/memory/import/undo", {"confirm": True})
            ok("A-24 legacy array undo", la_undo.get("ok") is True, la_undo)

        # Inline JSON param.
        inline_text = json.dumps(pack)
        inline = call("POST", "/memory/import/preview", {"json": inline_text})
        ok("A-24 inline json preview accepted", inline.get("ok") is True
           and inline.get("sourceFormat") == "json-v1", inline)

        # Tampered checksum / bad JSON / unknown schema rejected.
        tampered = work / "tampered.json"
        bad_pack = json.loads(json.dumps(pack))
        bad_pack["facts"][0]["content"] = "tampered content"
        tampered.write_text(json.dumps(bad_pack))
        tp = call("POST", "/memory/import/preview", {"path": str(tampered)})
        ok("A-24 tampered checksum rejected as invalid-pack", tp.get("ok") is False
           and tp.get("code") == "invalid-pack", tp)
        badjson = work / "bad.json"
        badjson.write_text("not json at all")
        bp = call("POST", "/memory/import/preview", {"path": str(badjson)})
        ok("A-24 bad JSON rejected invalid-json", bp.get("ok") is False
           and bp.get("code") == "invalid-json", bp)
        unknown = work / "unknown.json"
        unknown.write_text(json.dumps({"schema": "desire-memory/9", "facts": []}))
        up = call("POST", "/memory/import/preview", {"path": str(unknown)})
        ok("A-24 unknown schema rejected unsupported-schema", up.get("ok") is False
           and up.get("code") == "unsupported-schema", up)
        # Markdown regression: preview still works.
        md = call("POST", "/memory/import/preview", {"markdown": "### 事实\n\n- markdown fact for regression\n"})
        ok("A-24 markdown preview still works", md.get("ok") is True
           and md.get("sourceFormat") == "markdown"
           and (md.get("counts") or {}).get("new") == 1, md)
    finally:
        for fid in added_ids:
            if not fid:
                continue
            try:
                call("POST", "/memory/facts/delete", {"id": fid})
            except Exception:
                pass
        shutil.rmtree(work, ignore_errors=True)


# ---------------------------------------------------------------------------
# F-24 DPP adapter local Ed25519 signed export
# ---------------------------------------------------------------------------

def area_dpp_signed_export():
    work = pathlib.Path(tempfile.mkdtemp(prefix="v0953-dpp-"))
    tag = uuid.uuid4().hex[:6]
    adapter = f"v0953-signed-{tag}"
    try:
        seed = work / "adapter.json"
        seed.write_text(json.dumps({
            "format": "desire/adapter-1", "name": adapter, "version": 1,
            "hosts": [f"example-{tag}.test"], "pathPrefixes": ["/"],
            "notes": "signed export test",
            "protocolBody": {"views": {"List": {"selector": ".item", "item": ".row"}},
                             "signals": {}, "actions": []},
        }))
        imp = call("POST", "/dpp/adapters/import", {"path": str(seed)})
        ok("F-24 seed adapter imported", imp.get("ok") is True, imp)

        # Signing key: ensure creates once, idempotent.
        info1 = call("GET", "/dpp/signing-key")
        ok("F-24 signing key info shape", info1.get("ok") is True
           and isinstance(info1.get("exists"), bool), info1)
        ensure1 = call("POST", "/dpp/signing-key", {"action": "ensure"})
        ok("F-24 ensure creates key with sha256 fingerprint + public key",
           ensure1.get("ok") is True
           and str(ensure1.get("fingerprint", "")).startswith("sha256:")
           and len(str(ensure1.get("fingerprint", ""))) == 7 + 64
           and len(ensure1.get("publicKeyBase64") or "") > 20
           and "private" not in json.dumps(ensure1).lower(), ensure1)
        ensure2 = call("POST", "/dpp/signing-key", {"action": "ensure"})
        ok("F-24 ensure is idempotent", ensure2.get("ok") is True
           and ensure2.get("fingerprint") == ensure1.get("fingerprint"), ensure2)
        fp = ensure1.get("fingerprint")

        # Export signed package.
        signed_path = work / "signed.json"
        exp = call("POST", "/dpp/adapters/export",
                   {"name": adapter, "path": str(signed_path), "signed": True})
        ok("F-24 signed export ok with fingerprint", exp.get("ok") is True
           and exp.get("signed") is True and exp.get("fingerprint") == fp
           and signed_path.is_file()
           and "private" not in json.dumps(exp).lower(), exp)
        env = json.loads(signed_path.read_text()) if signed_path.is_file() else {}
        ok("F-24 exported file is a signed envelope",
           isinstance(env.get("payload"), dict)
           and isinstance(env.get("signature"), str) and env.get("publicKey")
           and env.get("keyFingerprint") == fp
           and env["payload"].get("name") == adapter
           and "sourceURL" not in env["payload"]
           and "packageHash" not in env["payload"], list(env.keys()))
        # Trust store: fingerprint auto-trusted as This Mac.
        trust = call("GET", "/dpp/adapter-trust")
        keys = trust.get("keys") or []
        self_key = next((k for k in keys if k.get("fingerprint") == fp), {})
        ok("F-24 self fingerprint trusted as This Mac", self_key.get("label") == "This Mac", trust)

        # Local import of signed package succeeds (payload unwrapped).
        signed_copy = work / "reimport.json"
        shutil.copy(signed_path, signed_copy)
        reimp = call("POST", "/dpp/adapters/import", {"path": str(signed_copy)})
        ok("F-24 signed package imports locally", reimp.get("ok") is True, reimp)

        # Tampered payload -> invalidSignature via local import.
        bad = json.loads(signed_path.read_text())
        bad["payload"]["notes"] = "evil change"
        bad_path = work / "tampered-signed.json"
        bad_path.write_text(json.dumps(bad))
        badimp = call("POST", "/dpp/adapters/import", {"path": str(bad_path)})
        ok("F-24 tampered signed package rejected",
           badimp.get("ok") is not True
           and ("invalidSignature" in json.dumps(badimp) or "signature" in json.dumps(badimp).lower()), badimp)

        # Unsigned export regression (no signed flag).
        plain_path = work / "unsigned.json"
        plain = call("POST", "/dpp/adapters/export", {"name": adapter, "path": str(plain_path)})
        ok("F-24 unsigned export unchanged", plain.get("ok") is True
           and "signed" not in plain
           and json.loads(plain_path.read_text()).get("name") == adapter, plain)

        # Rotate requires confirm; rotation keeps old fingerprint trusted and new trusted.
        no_confirm = call("POST", "/dpp/signing-key", {"action": "rotate"})
        ok("F-24 rotate requires confirm", no_confirm.get("ok") is False
           and no_confirm.get("code") == "confirm-required", no_confirm)
        rotated = call("POST", "/dpp/signing-key", {"action": "rotate", "confirm": True})
        ok("F-24 rotate returns new fingerprint + previous",
           rotated.get("ok") is True and rotated.get("fingerprint") != fp
           and rotated.get("previousFingerprint") == fp
           and str(rotated.get("fingerprint", "")).startswith("sha256:"), rotated)
        trust2 = call("GET", "/dpp/adapter-trust")
        fps2 = {k.get("fingerprint") for k in (trust2.get("keys") or [])}
        ok("F-24 old + new fingerprints both trusted after rotate",
           fp in fps2 and rotated.get("fingerprint") in fps2, trust2)
        # Private key sentinel: never in key info / trust / signing responses.
        sentinel = json.dumps([info1, ensure1, ensure2, exp, trust, rotated]).lower()
        ok("F-24 no private key field in any bridge response",
           "privatekey" not in sentinel and "privkey" not in sentinel)
        # Invalid action.
        bad_action = call("POST", "/dpp/signing-key", {"action": "nope"})
        ok("F-24 invalid signing-key action rejected", bad_action.get("ok") is False
           and bad_action.get("code") == "invalid-input", bad_action)
    finally:
        try:
            call("POST", "/dpp/adapters/remove", {"name": adapter})
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)


# ---------------------------------------------------------------------------
# W-25 Task config JSON round-trip + pack trigger restore
# ---------------------------------------------------------------------------

def area_task_portable():
    work = pathlib.Path(tempfile.mkdtemp(prefix="v0953-task-"))
    tag = uuid.uuid4().hex[:6]
    name = f"W25 Task {tag}"
    name2 = f"W25 Disabled {tag}"
    pack_name = f"W25 Pack {tag}"
    pack_file = work / "pack.json"
    created = []
    try:
        # Create context pack + task with timeZone, deeplink, retries, budget.
        cp = call("POST", "/context/packs", {"name": f"W25 Pack {tag}", "items": [
            {"kind": "text", "title": "Note", "source": "", "excerpt": "hello"}]})
        pack_id = cp.get("id") or (cp.get("pack") or {}).get("id")
        ok("W-25 seed context pack", cp.get("ok") is True or bool(pack_id), cp)
        made = call("POST", "/agent/tasks/create", {
            "name": name, "prompt": "summarize", "hour": 8, "minute": 30,
            "timeZone": "Asia/Shanghai", "retries": 2, "dailyTokenBudget": 50000})
        created.append(name)
        ok("W-25 seed task created", made.get("ok") is True, made)
        # Add deeplink trigger + context packs + disable second task via update endpoint.
        upd = call("POST", "/agent/tasks/update", {
            "name": name, "trigger": {"kind": "deeplink", "value": f"w25-{tag}"},
            "contextPackIDs": [pack_id] if pack_id else [],
            "enabled": True})
        ok("W-25 seed task trigger/context updated", upd.get("ok") is True, upd)
        made2 = call("POST", "/agent/tasks/create", {
            "name": name2, "prompt": "daily", "minutes": 120})
        created.append(name2)
        if made2.get("ok"):
            call("POST", "/agent/tasks/update", {"name": name2, "enabled": False})

        exported = call("GET", "/agent/tasks/export")
        raw = json.loads(exported.get("json") or "{}")
        ok("W-25 export schema desire-tasks/2", raw.get("schema") == "desire-tasks/2"
           and isinstance(raw.get("tasks"), list), raw.get("schema"))
        row = next((t for t in raw.get("tasks", []) if t.get("name") == name), {})
        ok("W-25 export includes timeZone/trigger/contextPacks/retries/budget",
           row.get("timeZone") == "Asia/Shanghai"
           and (row.get("trigger") or {}).get("kind") == "deeplink"
           and (row.get("trigger") or {}).get("value") == f"w25-{tag}"
           and row.get("contextPacks") == [f"W25 Pack {tag}"]
           and row.get("retryLimit") == 2
           and row.get("dailyTokenBudget") == 50000, row)
        row2 = next((t for t in raw.get("tasks", []) if t.get("name") == name2), {})
        ok("W-25 export keeps isEnabled=false", row2.get("isEnabled") is False, row2)
        ok("W-25 export has no webhook secrets", "signingSecret" not in json.dumps(raw)
           and "token" not in json.dumps(raw.get("tasks") or []))

        # Remove tasks, then import the exported JSON into an empty-ish state -> fields restored.
        call("POST", "/agent/tasks/remove", {"name": name})
        call("POST", "/agent/tasks/remove", {"name": name2})
        stripped = {"schema": "desire-tasks/2", "exportedAt": raw.get("exportedAt"),
                    "appVersion": raw.get("appVersion"),
                    "tasks": [row, row2]}
        imp = call("POST", "/agent/tasks/import", {"json": json.dumps(stripped)})
        ok("W-25 import adds 2 tasks with no skips", imp.get("ok") is True
           and imp.get("added") == 2 and imp.get("skipped") == [], imp)
        created.extend([name, name2])
        tasks = call("GET", "/agent/tasks").get("tasks") or []
        got = next((t for t in tasks if t.get("name") == name), {})
        got2 = next((t for t in tasks if t.get("name") == name2), {})
        ok("W-25 import restores timeZone/trigger/retries/budget/enabled",
           got.get("timeZone") == "Asia/Shanghai"
           and (got.get("trigger") or {}).get("kind") == "deeplink"
           and (got.get("trigger") or {}).get("value") == f"w25-{tag}"
           and got.get("retries") == 2
           and got.get("dailyTokenBudget") == 50000
           and got.get("enabled") is True, got)
        ok("W-25 import keeps disabled task disabled", got2.get("enabled") is False, got2)

        # Same-name import is skipped.
        dup = call("POST", "/agent/tasks/import", {"json": json.dumps(stripped)})
        details = dup.get("details") or []
        ok("W-25 duplicate names skipped with reason", dup.get("ok") is True
           and dup.get("added") == 0 and len(details) == 2
           and all(d.get("reason") == "name-conflict" for d in details), dup)

        # Legacy v1 import still works (enabled true).
        v1 = json.dumps({"tasks": [{"name": f"W25 Legacy {tag}", "prompt": "legacy",
                                   "everyMinutes": 60}]})
        legacy = call("POST", "/agent/tasks/import", {"json": v1})
        created.append(f"W25 Legacy {tag}")
        ok("W-25 legacy v1 import works", legacy.get("ok") is True
           and legacy.get("added") == 1, legacy)
        tasks2 = call("GET", "/agent/tasks").get("tasks") or []
        leg = next((t for t in tasks2 if t.get("name") == f"W25 Legacy {tag}"), {})
        ok("W-25 legacy task enabled", leg.get("enabled") is True, leg)

        # Invalid builtin / bad recurrence row skipped with details, valid row still imported.
        mixed = json.dumps({"schema": "desire-tasks/2", "tasks": [
            {"name": f"W25 BadRec {tag}", "prompt": "p",
             "recurrence": {"kind": "daily", "hour": 25, "minute": 0}},
            {"name": f"W25 BadBuiltin {tag}", "prompt": "p", "builtin": "nope",
             "recurrence": {"kind": "everyMinutes", "minutes": 30}},
            {"name": f"W25 Good {tag}", "prompt": "p",
             "recurrence": {"kind": "everyMinutes", "minutes": 30}},
        ]})
        mixed_imp = call("POST", "/agent/tasks/import", {"json": mixed})
        created.append(f"W25 Good {tag}")
        reasons = {d.get("name"): d.get("reason") for d in (mixed_imp.get("details") or [])}
        ok("W-25 invalid rows skipped with reasons, valid row imported",
           mixed_imp.get("ok") is True and mixed_imp.get("added") == 1
           and reasons.get(f"W25 BadRec {tag}") == "invalid-recurrence"
           and reasons.get(f"W25 BadBuiltin {tag}") == "invalid-builtin", mixed_imp)

        # Pack apply restores deeplink trigger (W-19 bug fix): export while task exists, then remove and re-apply.
        exp = call("POST", "/automation/pack/export", {
            "path": str(pack_file), "includeTasks": True, "includeWorkflows": False})
        ok("W-25 pack export ok", exp.get("ok") is True, exp)
        pack_raw = json.loads(pack_file.read_text()) if pack_file.is_file() else {}
        pack_row = next((t for t in pack_raw.get("tasks", []) if t.get("name") == name), {})
        ok("W-25 pack includes deeplink trigger", (pack_row.get("trigger") or {}).get("kind") == "deeplink", pack_row)
        call("POST", "/agent/tasks/remove", {"name": name})
        created.remove(name)
        pack_apply = call("POST", "/automation/pack/apply",
                          {"path": str(pack_file), "policy": "skip", "confirm": True})
        ok("W-25 pack apply creates task", pack_apply.get("ok") is True
           and name in (pack_apply.get("tasks") or []), pack_apply)
        created.append(name)
        tasks3 = call("GET", "/agent/tasks").get("tasks") or []
        restored = next((t for t in tasks3 if t.get("name") == name), {})
        ok("W-25 pack apply restores deeplink trigger", restored.get("enabled") is False
           and (restored.get("trigger") or {}).get("kind") == "deeplink"
           and (restored.get("trigger") or {}).get("value") == f"w25-{tag}", restored)

        # Bad schema rejected.
        bad = call("POST", "/agent/tasks/import",
                   {"json": json.dumps({"schema": "desire-tasks/9", "tasks": []})})
        ok("W-25 unknown schema rejected", bad.get("ok") is False
           and bad.get("code") == "unsupported-schema", bad)
    finally:
        for n in created:
            try:
                call("POST", "/agent/tasks/remove", {"name": n})
            except Exception:
                pass
        try:
            if pack_id:
                call("POST", "/context/packs/remove", {"id": pack_id})
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)


# ---------------------------------------------------------------------------
# V-25 VideoPro export queue persistence (self-restarting)
# ---------------------------------------------------------------------------

def area_video_export_queue():
    work = pathlib.Path(tempfile.mkdtemp(prefix="v0953-vq-"))
    tag = uuid.uuid4().hex[:6]
    src = work / "clip.mp4"
    out1 = work / "queued-a.mp4"
    out2 = work / "queued-b.mp4"
    subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi",
                    "-i", "testsrc2=size=320x180:rate=24:duration=1.5",
                    "-c:v", "libx264", "-pix_fmt", "yuv420p", "-y", str(src)], check=True)
    try:
        # Clear any leftovers.
        call("POST", "/video/edit", {"action": "exportqueue", "op": "clear-finished"})
        opened = call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        ok("V-25 open VideoPro editor tab", opened.get("index") is not None, opened)
        time.sleep(2.0)
        call("POST", "/video/edit", {"action": "new"})
        add = call("POST", "/video/edit", {"action": "addclip", "path": str(src)})
        ok("V-25 add clip", add.get("ok") is True, add)

        # Enqueue two exports; the queue serializes them so at least one stays queued/running
        # when we restart immediately afterwards.
        r1 = call("POST", "/video/edit", {"action": "export", "path": str(out1),
                                          "preset": {"codec": "h264", "height": 180,
                                                     "videoBitrateKbps": 800}, "queue": True})
        job1 = r1.get("job") or ""
        ok("V-25 enqueue returns job", r1.get("ok") is True and bool(job1), r1)
        # DEBUG hold: keep job1 paused after writing its temp file (before verification/move)
        # so it is still running when we restart (the hold gate clears on process exit).
        call("POST", "/diag/video-export/hold", {"job": job1, "release": False})
        wait_until(
            lambda: next((e for e in (call("POST", "/video/edit",
                                           {"action": "exportqueue", "op": "list"}).get("queue") or [])
                          if e.get("job") == job1), None),
            lambda e: bool(e) and e.get("state") == "running"
            and float(e.get("progress") or 0) >= 0.99, timeout=15)
        r2 = call("POST", "/video/edit", {"action": "export", "path": str(out2),
                                          "preset": {"codec": "h264", "height": 180,
                                                     "videoBitrateKbps": 800}, "queue": True})
        job2 = r2.get("job") or ""
        ok("V-25 enqueue second job", r2.get("ok") is True and bool(job2), r2)
        # Immediately verify queue list has at least one non-terminal entry before restart.
        q_before = call("POST", "/video/edit", {"action": "exportqueue", "op": "list"})
        entries_before = q_before.get("queue") or []
        pending_before = [e for e in entries_before if e.get("state") in ("queued", "running")]
        ok("V-25 queue lists newly queued/running entries", len(pending_before) >= 1, q_before)

        # Persistence file exists in dataDir storage (after debounce).
        data_dir = instance_data_dir()
        queue_file = pathlib.Path(data_dir) / "storage" / "video.exportQueue.json"
        persisted = wait_until(lambda: queue_file.is_file(), lambda v: bool(v), timeout=6)
        ok("V-25 queue file persisted on disk", bool(persisted) and queue_file.is_file(), str(queue_file))
        raw_file = json.loads(queue_file.read_text()) if queue_file.is_file() else {}
        ok("V-25 queue file schema", raw_file.get("schema") == "desire-video-export-queue/1"
           and isinstance(raw_file.get("entries"), list)
           and isinstance(raw_file.get("payloads"), dict), raw_file.get("schema"))

        # Graceful restart on same dataDir.
        restarted = restart_instance()
        ok("V-25 restart on same dataDir", restarted, "restart failed")
        if restarted:
            q_after = call("POST", "/video/edit", {"action": "exportqueue", "op": "list"})
            entries_after = q_after.get("queue") or []
            interrupted = [e for e in entries_after if e.get("state") == "interrupted"]
            ok("V-25 queued/running became interrupted after restart (not auto-run)",
               len(interrupted) >= 1
               and any(e.get("job") in (job1, job2) for e in interrupted)
               and entries_after
               and not any(e.get("state") in ("queued", "running") for e in entries_after),
               q_after)
            target = next((e for e in interrupted if e.get("job") == job2), None) or (interrupted[0] if interrupted else {})
            tj = target.get("job") or ""
            ok("V-25 interrupted entry exposes presetName/payloadOmitted fields",
               "presetName" in target and "payloadOmitted" in target, target)
            # Requeue an interrupted job (target may have output conflict if out2 exists; ensure deleted).
            for p in (out1, out2):
                try:
                    if os.path.exists(p):
                        os.unlink(p)
                except Exception:
                    pass
            if tj:
                rq = call("POST", "/video/edit", {"action": "exportqueue", "op": "requeue", "job": tj})
                ok("V-25 requeue creates new job", rq.get("ok") is True
                   and rq.get("retryOf") == tj and rq.get("job") != tj, rq)
                new_job = rq.get("job") or ""
                final = wait_until(
                    lambda: next((e for e in (call("POST", "/video/edit",
                                                   {"action": "exportqueue", "op": "list"}).get("queue") or [])
                                  if e.get("job") == new_job), None),
                    lambda e: bool(e) and e.get("state") in ("done", "failed", "cancelled"), timeout=60)
                ok("V-25 requeued export completes verified",
                   final is not None and final.get("state") == "done"
                   and final.get("verified") is True, final)
                # Clear finished removes done/cancelled records.
                cleared = call("POST", "/video/edit", {"action": "exportqueue", "op": "clear-finished"})
                q_clear = call("POST", "/video/edit", {"action": "exportqueue", "op": "list"})
                remaining = q_clear.get("queue") or []
                ok("V-25 clear-finished removes done/cancelled records",
                   cleared.get("ok") is True and cleared.get("removed", 0) >= 1
                   and not any(e.get("state") in ("done", "cancelled") for e in remaining), cleared)
            # Unknown/requeue-unavailable errors.
            bad_rq = call("POST", "/video/edit", {"action": "exportqueue", "op": "requeue",
                                                  "job": str(uuid.uuid4())})
            ok("V-25 requeue unknown job -> job-not-found", bad_rq.get("ok") is False
               and bad_rq.get("code") == "job-not-found", bad_rq)
            bad_cancel = call("POST", "/video/edit", {"action": "exportqueue", "op": "cancel",
                                                      "job": str(uuid.uuid4())})
            ok("V-25 cancel unknown job -> job-not-found", bad_cancel.get("ok") is False
               and bad_cancel.get("code") == "job-not-found", bad_cancel)
            # Jobs list contains exported job records with source videopro.
            jobs = call("GET", "/jobs?limit=100").get("jobs") or []
            vids = [j for j in jobs if j.get("source") == "videopro"]
            ok("V-25 Videopro export jobs exist in Job ledger", len(vids) >= 1, len(vids))
    finally:
        shutil.rmtree(work, ignore_errors=True)


# ---------------------------------------------------------------------------
# I-24 ImagePro batch edit presets + v2 pack batch section
# ---------------------------------------------------------------------------

def area_image_batch_presets():
    work = pathlib.Path(tempfile.mkdtemp(prefix="v0953-ibp-"))
    tag = uuid.uuid4().hex[:6]
    name = f"Batch {tag}"
    created_ids = []
    try:
        # list endpoint shape.
        listed0 = call("GET", "/image/batch-edit/presets")
        ok("I-24 list endpoint shape", listed0.get("ok") is True
           and isinstance(listed0.get("presets"), list)
           and listed0.get("limit") == 50, listed0)

        # save new preset.
        saved = call("POST", "/image/batch-edit/presets/save", {
            "name": name,
            "operation": {"format": "PNG", "quality": 0.8, "longEdge": 1600,
                          "cutout": True, "presetName": "Warm",
                          "adjustJSON": "{\"exposure\":0.1}"},
            "recursive": True})
        preset = saved.get("preset") or {}
        pid = preset.get("id") or ""
        if pid:
            created_ids.append(pid)
        ok("I-24 save normalizes format + keeps fields", saved.get("ok") is True
           and preset.get("format") == "png" and preset.get("quality") == 0.8
           and preset.get("longEdge") == 1600 and preset.get("cutout") is True
           and preset.get("recursive") is True
           and preset.get("adjustJSON") == "{\"exposure\":0.1}", saved)

        # same-name overwrite preserves id.
        saved2 = call("POST", "/image/batch-edit/presets/save", {
            "name": name.upper(),
            "operation": {"format": "jpeg", "quality": 0.9, "longEdge": 1200, "cutout": False},
            "recursive": False})
        preset2 = saved2.get("preset") or {}
        ok("I-24 same-name save overwrites preserving id", saved2.get("ok") is True
           and preset2.get("id") == pid and preset2.get("recursive") is False
           and preset2.get("format") == "jpeg", saved2)

        # validation: cutout + jpeg rejected, empty name rejected, bad quality rejected.
        bad_cut = call("POST", "/image/batch-edit/presets/save", {
            "name": "BadCut", "operation": {"format": "jpeg", "quality": 0.9, "cutout": True}})
        ok("I-24 cutout+jpeg rejected", bad_cut.get("ok") is False
           and bad_cut.get("code") == "invalid-cutout-format", bad_cut)
        bad_name = call("POST", "/image/batch-edit/presets/save", {
            "name": "   ", "operation": {"format": "jpeg", "quality": 0.9}})
        ok("I-24 empty name rejected", bad_name.get("ok") is False
           and bad_name.get("code") == "invalid-name", bad_name)
        bad_quality = call("POST", "/image/batch-edit/presets/save", {
            "name": "BadQ", "operation": {"format": "jpeg", "quality": 1.5}})
        ok("I-24 bad quality rejected", bad_quality.get("ok") is False
           and bad_quality.get("code") == "invalid-quality", bad_quality)

        # v2 preset pack includes batch section.
        out_dir = work / "packout"
        out_dir.mkdir()
        exp = call("POST", "/image/presets/pack/v2/export", {"parent": str(out_dir)})
        pack_path = pathlib.Path(str(exp.get("path") or ""))
        manifest = json.loads((pack_path / "manifest.json").read_text()) if (pack_path / "manifest.json").is_file() else {}
        presets_json = json.loads((pack_path / "presets.json").read_text()) if (pack_path / "presets.json").is_file() else {}
        ok("I-24 v2 export includes batch count + section",
           exp.get("ok") is True and pack_path.is_dir()
           and (exp.get("counts") or {}).get("batch", 0) >= 1
           and manifest.get("counts", {}).get("batch", 0) >= 1
           and any(b.get("name") == name for b in presets_json.get("batch") or []), exp)
        verify = call("POST", "/image/presets/pack/v2/verify", {"path": str(pack_path)})
        ok("I-24 v2 verify counts include batch", verify.get("ok") is True and verify.get("valid") is True
           and (verify.get("counts") or {}).get("batch", 0) >= 1, verify)

        # preview conflict -> rename; apply creates new; undo restores.
        prev = call("POST", "/image/presets/pack/v2/preview", {"path": str(pack_path), "policy": "rename"})
        items = prev.get("items") or []
        batch_items = [i for i in items if i.get("section") == "batch"]
        imported_name = f"{name} (Imported)"
        ok("I-24 v2 preview has batch conflict rename",
           prev.get("ok") is True and len(batch_items) >= 1
           and any(i.get("action") == "rename"
                   and (i.get("finalName") or "").lower() == imported_name.lower()
                   for i in batch_items), prev)
        before_count = len(call("GET", "/image/batch-edit/presets").get("presets") or [])
        ap = call("POST", "/image/presets/pack/v2/apply", {
            "planID": prev.get("planID"), "planHash": prev.get("planHash")})
        ok("I-24 v2 apply adds imported batch preset", ap.get("ok") is True, ap)
        after = call("GET", "/image/batch-edit/presets").get("presets") or []
        imported = next((p for p in after
                         if (p.get("name") or "").lower() == imported_name.lower()), None)
        if imported and imported.get("id"):
            created_ids.append(imported["id"])
        ok("I-24 imported batch preset exists",
           imported is not None and len(after) >= before_count,
           [p.get("name") for p in after])
        undo = call("POST", "/image/presets/pack/v2/undo", {})
        ok("I-24 v2 undo removes imported batch preset", undo.get("ok") is True
           and not any((p.get("name") or "").lower() == imported_name.lower()
                       for p in (call("GET", "/image/batch-edit/presets").get("presets") or [])), undo)

        # Delete by id.
        if pid:
            dele = call("POST", "/image/batch-edit/presets/delete", {"id": pid})
            ok("I-24 delete preset by id", dele.get("ok") is True
               and not any(p.get("id") == pid
                           for p in (call("GET", "/image/batch-edit/presets").get("presets") or [])), dele)
            created_ids = [i for i in created_ids if i != pid]
        missing = call("POST", "/image/batch-edit/presets/delete", {"id": str(uuid.uuid4())})
        ok("I-24 delete unknown preset -> preset-not-found", missing.get("ok") is False
           and missing.get("code") == "preset-not-found", missing)
    finally:
        for pid in created_ids:
            try:
                call("POST", "/image/batch-edit/presets/delete", {"id": pid})
            except Exception:
                pass
        shutil.rmtree(work, ignore_errors=True)


# ---------------------------------------------------------------------------
# O-26 XLSX print setup (read-only bridge)
# ---------------------------------------------------------------------------

def make_print_xlsx(path: pathlib.Path) -> None:
    ct = ('<?xml version="1.0" encoding="UTF-8"?>'
          '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
          '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
          '<Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
          '</Types>')
    rels = ('<?xml version="1.0" encoding="UTF-8"?>'
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
            '</Relationships>')
    workbook = ('<?xml version="1.0" encoding="UTF-8"?>'
                '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
                'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
                '<sheets><sheet name="Data" sheetId="1" r:id="rId1"/><sheet name="Other" sheetId="2" r:id="rId2"/></sheets>'
                '<definedNames>'
                '<definedName name="_xlnm.Print_Area" localSheetId="0">Data!$A$1:$D$5</definedName>'
                '<definedName name="_xlnm.Print_Titles" localSheetId="0">Data!$1:$1</definedName>'
                '</definedNames></workbook>')
    wrels = ('<?xml version="1.0" encoding="UTF-8"?>'
             '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
             '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
             '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/>'
             '</Relationships>')
    rows_xml = ""
    for r in range(1, 9):
        cells = "".join(
            f'<c r="{chr(64 + c)}{r}" t="inlineStr"><is><t>r{r}c{c}</t></is></c>'
            for c in range(1, 7))
        rows_xml += f'<row r="{r}">{cells}</row>'
    sheet1 = ('<?xml version="1.0" encoding="UTF-8"?>'
              '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
              '<sheetData>' + rows_xml + '</sheetData>'
              '<printOptions horizontalCentered="1" gridLines="1" headings="1"/>'
              '<pageMargins left="0.5" right="0.5" top="0.75" bottom="0.75" header="0.3" footer="0.3"/>'
              '<pageSetup orientation="landscape" paperSize="9" scale="90"/>'
              '</worksheet>')
    sheet2 = ('<?xml version="1.0" encoding="UTF-8"?>'
              '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
              '<sheetData><row r="1"><c r="A1"><v>1</v></c></row></sheetData></worksheet>')
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", ct)
        z.writestr("_rels/.rels", rels)
        z.writestr("xl/workbook.xml", workbook)
        z.writestr("xl/_rels/workbook.xml.rels", wrels)
        z.writestr("xl/worksheets/sheet1.xml", sheet1)
        z.writestr("xl/worksheets/sheet2.xml", sheet2)


def area_xlsx_print_setup():
    work = pathlib.Path(tempfile.mkdtemp(prefix="v0953-xlsx-"))
    try:
        good = work / "print.xlsx"
        make_print_xlsx(good)
        res = call("GET", f"/documents/xlsx/print-setup?path={urllib.request.quote(str(good))}&sheet=1")
        setup = res.get("setup") or {}
        applied = res.get("applied") or {}
        ok("O-26 print-setup returns setup + applied", res.get("ok") is True
           and res.get("sheet") == 1 and res.get("sheetName") == "Data", res)
        ok("O-26 print area parsed", setup.get("printAreas")
           and setup["printAreas"][0].get("ref") == "A1:D5"
           and setup["printAreas"][0].get("firstRow") == 1
           and setup["printAreas"][0].get("lastCol") == 4, setup)
        ok("O-26 print titles parsed", setup.get("titleRows") == ["1:1"], setup)
        ok("O-26 pageSetup/margins/printOptions parsed",
           setup.get("orientation") == "landscape" and setup.get("paperSize") == 9
           and setup.get("scale") == 90
           and (setup.get("margins") or {}).get("left") == 0.5
           and (setup.get("printOptions") or {}).get("gridLines") is True
           and (setup.get("printOptions") or {}).get("headings") is True
           and (setup.get("printOptions") or {}).get("horizontalCentered") is True, setup)
        ok("O-26 applied counts reflect area + repeated title row",
           applied.get("rowsIncluded") == 4 and applied.get("columnsIncluded") == 4
           and applied.get("sectionCount") == 1
           and applied.get("repeatedTitleRows") == 1
           and applied.get("truncated") is False
           and applied.get("htmlBytes", 0) > 100, applied)
        ok("O-26 response excludes cell data", "r1c1" not in json.dumps(res), res)

        # Sheet 2 has no settings -> defaults.
        res2 = call("GET", f"/documents/xlsx/print-setup?path={urllib.request.quote(str(good))}&sheet=2")
        setup2 = res2.get("setup") or {}
        ok("O-26 sheet without setup returns defaults", res2.get("ok") is True
           and setup2.get("printAreas") == [] and setup2.get("orientation") is None, res2)

        # Invalid sheet / missing file / not xlsx errors.
        bad_sheet = call("GET", f"/documents/xlsx/print-setup?path={urllib.request.quote(str(good))}&sheet=9")
        ok("O-26 invalid sheet rejected", bad_sheet.get("ok") is False
           and bad_sheet.get("code") == "invalid-sheet", bad_sheet)
        not_xlsx = work / "fake.txt"
        not_xlsx.write_text("plain")
        bad_ext = call("GET", f"/documents/xlsx/print-setup?path={urllib.request.quote(str(not_xlsx))}")
        ok("O-26 not-xlsx rejected", bad_ext.get("ok") is False
           and bad_ext.get("code") == "not-xlsx", bad_ext)
        missing = call("GET", f"/documents/xlsx/print-setup?path={urllib.request.quote(str(work / 'none.xlsx'))}")
        ok("O-26 missing file rejected", missing.get("ok") is False
           and missing.get("code") == "not-found", missing)
        no_path = call("GET", "/documents/xlsx/print-setup")
        ok("O-26 missing path rejected", no_path.get("ok") is False
           and no_path.get("code") == "invalid-input", no_path)
    finally:
        shutil.rmtree(work, ignore_errors=True)


# ---------------------------------------------------------------------------
# P-25 Promotion metrics import diff + undo
# ---------------------------------------------------------------------------

def area_promotion_metrics_diff_undo():
    work = pathlib.Path(tempfile.mkdtemp(prefix="v0953-pm-"))
    tag = uuid.uuid4().hex[:6]
    post_id = None
    try:
        call("POST", "/diag/promotion-metrics-undo/reset", {})
        created = call("POST", "/promotion/post", {
            "platform": "X", "title": f"P25 diff {tag}", "body": "local fixture",
            "status": "published", "url": f"https://example.com/{tag}/p25"})
        post_id = created.get("id")
        ok("P-25 seed post created", bool(post_id) and created.get("ok") is True, created)
        # Seed same-day same-provenance snapshot via manual metrics.
        # /promotion/metrics stamps snapshot.at = now, so today's date keeps the
        # snapshot on the same calendar day as the CSV row (classify matches by day).
        today = time.strftime("%Y-%m-%d")
        dated = f"{today}T00:00:00Z"
        seed = call("POST", "/promotion/metrics", {
            "idOrURL": post_id, "views": 100, "likes": 5, "comments": 1,
            "sourceKind": "csv", "sourceLabel": "export", "observedAt": dated,
            "windowStart": dated, "windowEnd": dated})
        ok("P-25 seed snapshot recorded", seed.get("ok") is True, seed)

        text = (
            "url,title,views,likes,comments,date,source kind,source label,observed at,window start,window end\n"
            f"https://example.com/{tag}/p25,P25 diff {tag},150,7,,{today},csv,export,"
            f"{dated},{dated},{dated}\n"
            f"https://example.com/{tag}/nope,Unmatched,1,0,0,{today},csv,export,{dated},{dated},{dated}\n"
        )
        prev = call("POST", "/promotion/metrics/import/preview", {"text": text})
        entries = prev.get("entries") or []
        ok("P-25 preview classifies replace + unmatched", prev.get("ok") is True
           and prev.get("applied") is False
           and (prev.get("counts") or {}).get("replace") == 1
           and prev.get("matched") == 1 and prev.get("unmatched") == 1
           and len(entries) == 1
           and entries[0].get("action") == "replace"
           and (entries[0].get("before") or {}).get("views") == 100
           and (entries[0].get("after") or {}).get("views") == 150
           and (entries[0].get("after") or {}).get("comments") == 1
           and (entries[0].get("before") or {}).get("likes") == 5, prev)
        plan_id = prev.get("planID") or ""
        plan_hash = prev.get("planHash") or ""
        ok("P-25 preview returns planID/planHash/expiresAt",
           bool(plan_id) and bool(plan_hash) and prev.get("expiresAt") is not None, prev)

        # confirm / stale / unknown plan checks (zero writes).
        state_before = call("GET", "/promotion/state")
        p_before = next((p for p in state_before.get("posts") or [] if p.get("id") == post_id), {})
        ok("P-25 preview wrote nothing", (p_before.get("metrics") or {}).get("views") == 100, p_before.get("metrics"))
        no_confirm = call("POST", "/promotion/metrics/import/apply",
                          {"planID": plan_id, "planHash": plan_hash})
        ok("P-25 apply requires confirm", no_confirm.get("ok") is False
           and no_confirm.get("code") == "confirm-required", no_confirm)
        bad_hash = call("POST", "/promotion/metrics/import/apply",
                        {"planID": plan_id, "planHash": "bad", "confirm": True})
        ok("P-25 apply stale hash rejected", bad_hash.get("ok") is False
           and bad_hash.get("code") == "stale-plan", bad_hash)
        unknown = call("POST", "/promotion/metrics/import/apply",
                       {"planID": str(uuid.uuid4()), "planHash": plan_hash, "confirm": True})
        ok("P-25 apply unknown plan rejected", unknown.get("ok") is False
           and unknown.get("code") == "plan-not-found", unknown)

        # Apply.
        applied = call("POST", "/promotion/metrics/import/apply",
                       {"planID": plan_id, "planHash": plan_hash, "confirm": True})
        ok("P-25 apply replaces values and offers undo", applied.get("ok") is True
           and applied.get("applied") is True
           and applied.get("replaced") == 1 and applied.get("appended") == 0
           and applied.get("undoAvailable") is True, applied)
        state_after = call("GET", "/promotion/state")
        p_after = next((p for p in state_after.get("posts") or [] if p.get("id") == post_id), {})
        ok("P-25 post metrics updated after apply",
           (p_after.get("metrics") or {}).get("views") == 150
           and (p_after.get("metrics") or {}).get("likes") == 7
           and (p_after.get("metrics") or {}).get("comments") == 1, p_after.get("metrics"))
        status = call("GET", "/promotion/metrics/import/undo-status")
        ok("P-25 undo-status reports available", status.get("ok") is True
           and status.get("undoAvailable") is True, status)

        # Undo restores previous metrics.
        und = call("POST", "/promotion/metrics/import/undo", {"confirm": True})
        ok("P-25 undo restores posts", und.get("ok") is True
           and und.get("restoredPosts") == 1, und)
        state_undo = call("GET", "/promotion/state")
        p_undo = next((p for p in state_undo.get("posts") or [] if p.get("id") == post_id), {})
        ok("P-25 metrics back to previous after undo",
           (p_undo.get("metrics") or {}).get("views") == 100
           and (p_undo.get("metrics") or {}).get("likes") == 5
           and (p_undo.get("metrics") or {}).get("comments") == 1, p_undo.get("metrics"))
        undo_again = call("POST", "/promotion/metrics/import/undo", {"confirm": True})
        ok("P-25 second undo -> undo-unavailable", undo_again.get("ok") is False
           and undo_again.get("code") == "undo-unavailable", undo_again)

        # Undo conflict: apply, change metrics via /promotion/metrics, then undo -> conflict.
        prev2 = call("POST", "/promotion/metrics/import/preview", {"text": text})
        ap2 = call("POST", "/promotion/metrics/import/apply",
                   {"planID": prev2.get("planID"), "planHash": prev2.get("planHash"), "confirm": True})
        ok("P-25 second apply ok", ap2.get("ok") is True, ap2)
        call("POST", "/promotion/metrics", {"idOrURL": post_id, "views": 999,
                                            "sourceKind": "manual", "observedAt": dated})
        conflict = call("POST", "/promotion/metrics/import/undo", {"confirm": True})
        ok("P-25 undo-conflict when metrics changed", conflict.get("ok") is False
           and conflict.get("code") == "undo-conflict", conflict)
        # Confirm requires confirm.
        no_conf = call("POST", "/promotion/metrics/import/undo", {})
        ok("P-25 undo requires confirm", no_conf.get("ok") is False
           and no_conf.get("code") == "confirm-required", no_conf)

        # Legacy /promotion/metrics/import apply:true still works with old fields + undo.
        call("POST", "/diag/promotion-metrics-undo/reset", {})
        legacy_text = (
            "url,views,likes,date,source kind,observed at,window start,window end\n"
            f"https://example.com/{tag}/p25,321,9,{today},csv,{dated},{dated},{dated}\n")
        dry = call("POST", "/promotion/metrics/import", {"text": legacy_text, "apply": False})
        ok("P-25 legacy dry-run keeps old fields + new diff fields", dry.get("ok") is True
           and dry.get("applied") is False
           and dry.get("rows") == 1 and dry.get("matched") == 1
           and isinstance(dry.get("preview"), list) and dry["preview"]
           and "provenance" in dry["preview"][0]
           and "action" in dry["preview"][0]
           and dry["preview"][0].get("action") == "replace"
           and dry.get("planID"), dry)
        legacy_apply = call("POST", "/promotion/metrics/import", {"text": legacy_text, "apply": True})
        ok("P-25 legacy apply:true works and records undo",
           legacy_apply.get("ok") is True and legacy_apply.get("applied") is True
           and legacy_apply.get("imported") == 1
           and legacy_apply.get("matched") == 1
           and legacy_apply.get("undoAvailable") is True, legacy_apply)
        legacy_undo = call("POST", "/promotion/metrics/import/undo", {"confirm": True})
        ok("P-25 legacy apply can be undone", legacy_undo.get("ok") is True, legacy_undo)
    finally:
        if post_id:
            try:
                call("POST", "/promotion/post/remove", {"id": post_id})
            except Exception:
                pass
        try:
            call("POST", "/diag/promotion-metrics-undo/reset", {})
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)


AREAS = {
    "bookmark-portable": area_bookmark_portable,
    "memory-json-backup": area_memory_json_backup,
    "dpp-signed-export": area_dpp_signed_export,
    "task-portable": area_task_portable,
    "video-export-queue": area_video_export_queue,
    "image-batch-presets": area_image_batch_presets,
    "xlsx-print-setup": area_xlsx_print_setup,
    "promotion-metrics-diff-undo": area_promotion_metrics_diff_undo,
}


def main():
    only = []
    if "--only" in sys.argv:
        i = sys.argv.index("--only")
        only = [sys.argv[i + 1]] if i + 1 < len(sys.argv) else []
    if not guard_single_dev_instance():
        return 3
    state_now = call("GET", "/state")
    startup = state_now.get("startup") or {}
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
    print(f"\nv0.9.53 E2E ({','.join(only) or 'all'}): {len(checks)-len(failed)}/{len(checks)} 通过")
    for l in failed:
        print("  ✗", l)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
