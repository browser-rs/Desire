#!/usr/bin/env python3
"""v0.9.48 新功能定向桥验收（封闭实例，全自动）：
B-18 书签重定向 plan/apply/undo；A-19 会话草稿 debug set/state/clear；
F-19 DPP update preview 错误/校验；O-19 XLSX sheets rename/add/duplicate/move/delete；
I-19 批量水印 start/manifest；P-20 ICS preview/export/empty。"""
import base64
import json
import os
import pathlib
import shutil
import sys
import tempfile
import time
import urllib.request
import uuid
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:400]}"), flush=True)


def call(method, path, body=None, timeout=40):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def make_xlsx(path):
    workbook = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
                'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
                '<sheets><sheet name="Alpha" sheetId="1" r:id="rId1"/>'
                '<sheet name="Beta" sheetId="2" r:id="rId2"/></sheets></workbook>')
    rels = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
            '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/></Relationships>')
    types = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
             '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
             '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
             '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
             '<Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>')

    def sheet(text):
        return ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
                f'<sheetData><row r="1"><c r="A1" t="inlineStr"><is><t>{text}</t></is></c></row></sheetData></worksheet>')
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", types)
        z.writestr("_rels/.rels", '<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>')
        z.writestr("xl/workbook.xml", workbook)
        z.writestr("xl/_rels/workbook.xml.rels", rels)
        z.writestr("xl/worksheets/sheet1.xml", sheet("alpha"))
        z.writestr("xl/worksheets/sheet2.xml", sheet("beta"))


def main():
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated":
        print("✗ 需要封闭实例")
        return 2
    tmp = tempfile.mkdtemp(prefix="desire-v0948-")
    try:
        # A-19 draft debug bridge
        conv_id = str(uuid.uuid4())
        payload = {"format": "desire-conversation/1", "exportedAt": int(time.time()),
                   "title": "v0948 draft fixture", "model": "fake",
                   "messages": [{"id": str(uuid.uuid4()), "role": "user", "content": "hello", "createdAt": int(time.time())}]}
        imported = call("POST", "/agent/conversations/import", {"json": json.dumps(payload, ensure_ascii=False)})
        cid = imported.get("id")
        if not cid:
            ok("A-19 import conversation fixture", False, imported)
        else:
            setres = call("POST", "/diag/agent-draft", {"action": "set", "text": "草稿 hello 123"})
            got = call("POST", "/diag/agent-draft", {"action": "state"})
            ok("A-19 draft set/state", setres.get("ok") is True and got.get("draft") == "草稿 hello 123", got)
            call("POST", "/diag/agent-draft", {"action": "clear"})
            got2 = call("POST", "/diag/agent-draft", {"action": "state"})
            ok("A-19 draft clear", got2.get("draft") == "", got2)
            try:
                call("POST", "/conversations/delete", {"id": cid})
            except Exception:
                pass

        # B-18 bookmarks redirect
        tag = uuid.uuid4().hex[:8]
        old_url = f"https://old-{tag}.example/a"
        new_url = f"https://new-{tag}.example/a"
        dup_url = f"https://existing-{tag}.example/b"
        call("POST", "/bookmarks/add", {"title": "Old Bookmark", "url": old_url})
        call("POST", "/bookmarks/add", {"title": "Existing", "url": dup_url})
        def flatten_tree(nodes):
            out = []
            for n in nodes or []:
                if n.get("url"):
                    out.append(n)
                out.extend(flatten_tree(n.get("children")))
            return out
        tree_rows = flatten_tree(call("GET", "/bookmarks?tree=1").get("tree", []))
        id1 = next((e.get("id") for e in tree_rows if e.get("url") == old_url), None)
        ok("B-18 bookmark fixture added", bool(id1), tree_rows[-3:])
        if id1:
            entry = [{"id": id1, "title": "Old Bookmark", "oldURL": old_url, "destination": new_url}]
            preview = call("POST", "/bookmarks/redirects/preview", {"entries": entry})
            plan_hash = preview.get("planHash", preview.get("planID"))
            ok("B-18 redirect preview updatable",
               preview.get("ok") is True and any(i.get("id") == id1 and i.get("classification") == "updatable"
                                                  for i in preview.get("items", [])), preview)
            applied = call("POST", "/bookmarks/redirects/apply",
                           {"entries": entry, "bookmarkIDs": [id1], "planHash": plan_hash, "confirm": True})
            ok("B-18 redirect apply", applied.get("ok") is True and applied.get("updated") == 1, applied)
            entries2 = call("GET", "/bookmarks").get("entries", [])
            ok("B-18 URL updated", any(e.get("title") == "Old Bookmark" and e.get("url") == new_url for e in entries2), entries2)
            undo = call("POST", "/bookmarks/redirects/undo", {"confirm": True})
            ok("B-18 redirect undo", undo.get("ok") is True and undo.get("restored") == 1, undo)
            entries3 = call("GET", "/bookmarks").get("entries", [])
            ok("B-18 URL restored", any(e.get("title") == "Old Bookmark" and e.get("url") == old_url for e in entries3), entries3)
            call("POST", "/bookmarks/remove", {"id": id1})
            tree_after = flatten_tree(call("GET", "/bookmarks?tree=1").get("tree", []))
            for e in tree_after:
                if e.get("url") == dup_url:
                    call("POST", "/bookmarks/remove", {"id": e.get("id")})

        # O-19 XLSX sheet management
        xlsx = os.path.join(tmp, "book.xlsx")
        make_xlsx(xlsx)
        sheets = call("GET", "/spreadsheet/sheets?path=" + urllib.request.quote(xlsx))
        ok("O-19 sheets read", sheets.get("ok") is True and [s["name"] for s in sheets.get("sheets", [])] == ["Alpha", "Beta"], sheets)
        r = call("POST", "/documents/spreadsheet/sheet-op", {"path": xlsx, "op": "rename", "sheet": 2, "name": "Report"})
        ok("O-19 rename sheet", r.get("ok") is True and [s["name"] for s in r.get("sheets", [])] == ["Alpha", "Report"], r)
        r = call("POST", "/documents/spreadsheet/sheet-op", {"path": xlsx, "op": "duplicate", "sheet": 1, "name": "Copy"})
        ok("O-19 duplicate sheet", r.get("ok") is True and [s["name"] for s in r.get("sheets", [])] == ["Alpha", "Copy", "Report"], r)
        r = call("POST", "/documents/spreadsheet/sheet-op", {"path": xlsx, "op": "add", "name": "Notes", "after": 1})
        ok("O-19 add sheet", r.get("ok") is True and [s["name"] for s in r.get("sheets", [])] == ["Alpha", "Notes", "Copy", "Report"], r)
        r = call("POST", "/documents/spreadsheet/sheet-op", {"path": xlsx, "op": "move", "sheet": 2, "to": 4})
        ok("O-19 move sheet", r.get("ok") is True and [s["name"] for s in r.get("sheets", [])] == ["Alpha", "Copy", "Report", "Notes"], r)
        r = call("POST", "/documents/spreadsheet/sheet-op", {"path": xlsx, "op": "delete", "sheet": 2, "confirm": False})
        ok("O-19 delete needs confirm", r.get("ok") is False and r.get("code") == "confirm-required", r)
        r = call("POST", "/documents/spreadsheet/sheet-op", {"path": xlsx, "op": "delete", "sheet": 2, "confirm": True})
        ok("O-19 delete sheet", r.get("ok") is True and [s["name"] for s in r.get("sheets", [])] == ["Alpha", "Report", "Notes"], r)
        rd = call("GET", "/spreadsheet?path=" + urllib.request.quote(xlsx) + "&sheet=2")
        ok("O-19 read reordered sheet", rd.get("ok") is True and "Report" in json.dumps(rd, ensure_ascii=False), rd)
        with zipfile.ZipFile(xlsx) as z:
            wb = z.read("xl/workbook.xml").decode()
            ok("O-19 workbook has stable names", 'name="Report"' in wb and 'name="Notes"' in wb and 'name="Alpha"' in wb)
        # invalid name / last sheet
        bad = call("POST", "/documents/spreadsheet/sheet-op", {"path": xlsx, "op": "rename", "sheet": 1, "name": "A/B"})
        ok("O-19 invalid name rejected", bad.get("ok") is False and bad.get("code") == "invalid-name", bad)

        # P-20 calendar ICS
        prev = call("GET", "/promotion/calendar/ics/preview?drafts=1&runbook=1")
        ok("P-20 ICS preview", prev.get("ok") is True and "total" in prev, prev)
        empty_ics = os.path.join(tmp, "empty.ics")
        ex = call("POST", "/promotion/calendar/ics/export", {"path": empty_ics, "drafts": False, "published": False,
                                                              "campaigns": False, "runbook": False, "overwrite": True})
        # 若当前实例有运营数据则会成功；否则应为 empty-selection；至少结构不崩
        ok("P-20 ICS export structured", ("ok" in ex) and (ex.get("ok") or ex.get("code") in ("empty-selection",)), ex)
        if ex.get("ok"):
            content = open(empty_ics, encoding="utf-8").read()
            ok("P-20 ICS header/footer", content.startswith("BEGIN:VCALENDAR\r\n") and content.endswith("END:VCALENDAR\r\n"))
            os.remove(empty_ics)

        # I-19 batch watermark
        img_dir = os.path.join(tmp, "images")
        os.makedirs(img_dir)
        png = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")
        for name in ("one.png", "two.png"):
            open(os.path.join(img_dir, name), "wb").write(png)
        started = call("POST", "/image/batch-watermark/start",
                       {"folder": img_dir, "watermark": {"kind": "text", "text": "TEST", "opacity": 0.5}})
        ok("I-19 batch watermark start", started.get("ok") is True and started.get("jobID"), started)
        if started.get("jobID"):
            jid = started["jobID"]
            manifest = None
            for _ in range(60):
                manifest = call("GET", "/image/batch-watermark/manifest?jobID=" + jid)
                if manifest.get("ok") and manifest.get("jobState") in ("done", "failed", "cancelled"):
                    break
                time.sleep(0.25)
            ok("I-19 manifest summary", manifest and manifest.get("ok") is True
               and manifest.get("summary", {}).get("total") == 2
               and manifest.get("summary", {}).get("done") == 2, manifest)
            ok("I-19 Watermarked output", os.path.exists(os.path.join(img_dir, "Watermarked", "manifest.json"))
               and os.path.exists(os.path.join(img_dir, "Watermarked", "one.png")))
            rs = call("POST", "/image/batch-watermark/retry", {"jobID": jid})
            ok("I-19 retry no failed", rs.get("ok") is False and rs.get("code") == "no-failed-items", rs)

        # F-19 DPP preview errors
        nf = call("POST", "/dpp/adapters/update/preview", {"name": "no-such-adapter-v0948"})
        ok("F-19 unknown adapter rejected", nf.get("ok") is False and nf.get("code") == "adapter-not-found", nf)

        # W-20 schedules endpoint remains readable
        sched = call("GET", "/workflow/schedules")
        ok("W-20 schedules readable", "schedules" in sched, sched)

        # v0.9.48 routes are self-described in GET / endpointCatalog.
        index = call("GET", "/")
        paths = {ep.get("path") for ep in index.get("endpoints", []) if isinstance(ep, dict)}
        ok("v0.9.48 endpoint catalog includes new routes",
           {"/bookmarks/redirects/preview", "/video/color-look-pack/export",
            "/diag/image-batch-watermark/preset", "/diag/dpp/update/preview-local"} <= paths,
           len(paths))
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nv0.9.48 定向 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
