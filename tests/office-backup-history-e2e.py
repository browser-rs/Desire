#!/usr/bin/env python3
"""Office 多代保存备份历史与恢复 E2E（v0.9.39 O-12）。

覆盖：docx 连续 5 次保存 → .bak 为上一版、history 保留最近 3 份（最旧裁掉）；
list 的 .bak/历史 zip 校验与统计；restore confirm/未知/非法/不支持类型错误；
restore 成功（目标=所选历史、.bak=恢复前当前、选中条目保留）；损坏条目 invalid 且不可恢复；
pptx 批注与 xlsx 结构原地写入同样产生历史；写入失败 rollback 恢复 .bak/历史零修改；
JSON/TSV 非支持扩展保持旧 .bak 不进历史；officebackuphistory 快照 PNG。
前置：封闭实例。不占前台、不联网。
"""
import hashlib
import json
import os
import pathlib
import re
import shutil
import sys
import tempfile
import urllib.error
import urllib.request
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
ENTRY_RE = re.compile(r"^backup-\d{8}-\d{6}-\d{3}-[0-9a-f]{8}$")


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:400]}"), flush=True)


def call(method, path, body=None, timeout=180):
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


def make_docx(path: pathlib.Path, text: str):
    content_types = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
</Types>"""
    rels = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>"""
    doc = f"""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>
<w:p><w:r><w:t>{text}</w:t></w:r></w:p>
<w:p><w:r><w:t>second paragraph</w:t></w:r></w:p>
</w:body></w:document>"""
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", content_types)
        z.writestr("_rels/.rels", rels)
        z.writestr("word/document.xml", doc)


def docx_xml(path: pathlib.Path) -> str:
    with zipfile.ZipFile(path) as z:
        return z.read("word/document.xml").decode("utf-8")


def zip_ok(path: pathlib.Path) -> bool:
    try:
        with zipfile.ZipFile(path) as z:
            return z.testzip() is None
    except Exception:
        return False


def write_xlsx(path: pathlib.Path):
    ct = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"
    wt = "application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"
    content_types = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        f'<Override PartName="/xl/workbook.xml" ContentType="{ct}"/>'
        f'<Override PartName="/xl/worksheets/sheet1.xml" ContentType="{wt}"/>'
        "</Types>")
    rels = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        "</Relationships>")
    workbook = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"'
        ' xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="Data" sheetId="1" r:id="rId1"/></sheets></workbook>')
    workbook_rels = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        "</Relationships>")
    sheet1 = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<dimension ref="A1:B2"/><sheetData>'
        '<row r="1"><c r="A1" t="inlineStr"><is><t>name</t></is></c>'
        '<c r="B1" t="inlineStr"><is><t>qty</t></is></c></row>'
        '<row r="2"><c r="A2" t="inlineStr"><is><t>apple</t></is></c><c r="B2"><v>1</v></c></row>'
        "</sheetData></worksheet>")
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", content_types)
        z.writestr("_rels/.rels", rels)
        z.writestr("xl/workbook.xml", workbook)
        z.writestr("xl/_rels/workbook.xml.rels", workbook_rels)
        z.writestr("xl/worksheets/sheet1.xml", sheet1)


def history_ids(target: pathlib.Path):
    directory = target.parent / ("." + target.name + ".history")
    if not directory.is_dir():
        return []
    return sorted(p.name for p in directory.iterdir()
                  if p.is_dir() and ENTRY_RE.match(p.name))


def entry_file(target: pathlib.Path, entry_id: str):
    return target.parent / ("." + target.name + ".history") / entry_id / target.name


def state_snapshot(target: pathlib.Path):
    """目标、.bak 与 history 目录下所有文件的哈希快照。"""
    result = {}
    for p in [target, pathlib.Path(str(target) + ".bak")]:
        if p.is_file():
            result[str(p)] = sha(p)
    directory = target.parent / ("." + target.name + ".history")
    if directory.is_dir():
        for p in sorted(directory.rglob("*")):
            if p.is_file():
                result[str(p)] = sha(p)
    return result


def list_backups(target: pathlib.Path):
    return call("POST", "/documents/backups", {"path": str(target)})


def restore_backup(target: pathlib.Path, entry_id: str, confirm=True):
    body = {"path": str(target), "id": entry_id}
    if confirm:
        body["confirm"] = True
    return call("POST", "/documents/backups/restore", body)


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-o12-backup-", dir=instance_data_dir()))
    workspace = pathlib.Path(call("GET", "/state").get("agentWorkspace") or "")
    legacy_dir = None
    try:
        ok("四项封闭门", startup.get("dataDir") and startup.get("prefs") == "isolated"
           and startup.get("secrets") == "file" and startup.get("windowFrames") == "blocked")

        # ---------- DOCX：5 次保存 → .bak 上一版、history 3 份 ----------
        doc = work / "报告.v2.docx"
        make_docx(doc, "v0")
        saved_ok = True
        for step in range(1, 6):
            res = call("POST", "/documents/docx/edit", {
                "path": str(doc), "paragraph": 1, "value": f"v{step}"})
            if res.get("ok") is not True:
                saved_ok = False
                print("docx save failed", step, res)
        ok("DOCX 连续 5 次保存成功", saved_ok and doc.is_file() and zip_ok(doc))
        bak = pathlib.Path(str(doc) + ".bak")
        ids = history_ids(doc)
        versions = {}
        for eid in ids:
            f = entry_file(doc, eid)
            versions[eid] = docx_xml(f) if f.is_file() else ""
        version_labels = {eid: next((v for v in ("v0", "v1", "v2", "v3", "v4", "v5")
                                    if f">{v}</w:t>" in xml), "?")
                          for eid, xml in versions.items()}
        ok("DOCX .bak 是上次保存 v4，目标是 v5",
           bak.is_file() and zip_ok(bak)
           and ">v4</w:t>" in docx_xml(bak) and ">v5</w:t>" not in docx_xml(bak)
           and ">v5</w:t>" in docx_xml(doc))
        ok("history 目录为隐藏 .报告.v2.docx.history 且恰有 3 条",
           (doc.parent / ".报告.v2.docx.history").is_dir() and len(ids) == 3
           and all(ENTRY_RE.match(i) for i in ids), ids)
        ok("history 保留 v1/v2/v3、最旧 v0 被裁",
           sorted(version_labels.values()) == ["v1", "v2", "v3"], version_labels)

        listed = list_backups(doc)
        hist = listed.get("history") or []
        ok("list 返回 .bak 状态与 3 条有效历史统计",
           listed.get("ok") is True and listed.get("supported") is True
           and listed.get("backupAvailable") is True and listed.get("backupValid") is True
           and listed.get("backupBytes") == bak.stat().st_size
           and listed.get("maxHistory") == 3 and len(hist) == 3
           and listed.get("invalidCount") == 0 and all(h.get("valid") is True for h in hist)
           and listed.get("totalBytes") == sum(h.get("bytes", 0) for h in hist)
           and listed.get("totalBytes", 0) > 0, listed)

        v2_id = next(eid for eid, label in version_labels.items() if label == "v2")
        v2_before = state_snapshot(doc)
        no_confirm = restore_backup(doc, v2_id, confirm=False)
        unknown = restore_backup(doc, "backup-20200101-000000-000-1234abcd")
        malformed = restore_backup(doc, "../../escape")
        ok("restore 缺 confirm → confirm-required；未知 → history-not-found；非法 id → invalid-input",
           no_confirm.get("code") == "confirm-required"
           and unknown.get("code") == "history-not-found"
           and malformed.get("code") == "invalid-input"
           and state_snapshot(doc) == v2_before,
           (no_confirm, unknown, malformed))

        # 非支持扩展
        note_json = work / "note.json"
        note_json.write_text("{}", encoding="utf-8")
        json_list = list_backups(note_json)
        json_restore = restore_backup(note_json, v2_id)
        ok("非支持扩展 JSON：list supported=false/空历史，restore unsupported-type",
           json_list.get("ok") is True and json_list.get("supported") is False
           and (json_list.get("history") or []) == []
           and json_restore.get("code") == "unsupported-type", (json_list, json_restore))

        # 恢复 v2：当前 v5 进 .bak，v4 轮换进历史，选中 v2 保留。
        restored = restore_backup(doc, v2_id, confirm=True)
        listed2 = list_backups(doc)
        ids2 = [h.get("id") for h in (listed2.get("history") or [])]
        ok("restore 成功：目标=v2、.bak=恢复前 v5、选中条目保留",
           restored.get("ok") is True and restored.get("restored") is True
           and restored.get("historyID") == v2_id
           and pathlib.Path(restored.get("backupPath") or "").is_file()
           and ">v2</w:t>" in docx_xml(doc) and ">v5</w:t>" not in docx_xml(doc)
           and bak.is_file() and ">v5</w:t>" in docx_xml(bak)
           and v2_id in ids2 and entry_file(doc, v2_id).is_file()
           and docx_xml(entry_file(doc, v2_id)).find(">v2</w:t>") >= 0,
           (restored, listed2))

        # 损坏一条历史 → invalid，restore invalid-backup 且当前/.bak/历史不变。
        remaining = [h.get("id") for h in (listed2.get("history") or [])
                     if h.get("id") != v2_id and h.get("valid") is True]
        ok("恢复后仍有可损坏的其它有效历史条目", len(remaining) >= 1, listed2)
        corrupt_id = remaining[0]
        corrupt_file = entry_file(doc, corrupt_id)
        corrupt_file.write_bytes(b"not a zip archive")
        listed3 = list_backups(doc)
        bad_row = next((h for h in (listed3.get("history") or [])
                        if h.get("id") == corrupt_id), {})
        ok("损坏历史条目标 invalid 而非删除",
           listed3.get("invalidCount") == 1 and bad_row.get("valid") is False
           and bad_row.get("id") == corrupt_id
           and len(listed3.get("history") or []) == 3, listed3)
        corrupt_before = state_snapshot(doc)
        bad_restore = restore_backup(doc, corrupt_id, confirm=True)
        ok("损坏历史 restore → invalid-backup 且目标/.bak/历史零修改",
           bad_restore.get("code") == "invalid-backup"
           and state_snapshot(doc) == corrupt_before, bad_restore)

        # 写入失败 rollback：目标不是合法 zip → 补丁器失败 → 恢复 .bak/历史。
        broken = work / "broken.docx"
        make_docx(broken, "ok0")
        call("POST", "/documents/docx/edit", {"path": str(broken), "paragraph": 1, "value": "ok1"})
        call("POST", "/documents/docx/edit", {"path": str(broken), "paragraph": 1, "value": "ok2"})
        broken.write_bytes(b"corrupt docx bytes")
        broken_before = state_snapshot(broken)
        failed_write = call("POST", "/documents/docx/edit", {
            "path": str(broken), "paragraph": 1, "value": "SHOULD-NOT-WRITE"})
        ok("写入失败路径 rollback：返回失败且 .bak/历史恢复零修改",
           failed_write.get("ok") is not True
           and state_snapshot(broken) == broken_before, failed_write)

        # ---------- PPTX：4 次批注原地保存 → history 3 条 ----------
        deck = work / "deck.pptx"
        exported = call("POST", "/documents/presentation/export", {
            "outline": "# Backup Deck\n## First\n- one", "path": str(deck)})
        pptx_ok = exported.get("ok") is True and deck.is_file()
        for i in range(1, 5):
            added = call("POST", "/documents/pptx/comments", {
                "path": str(deck), "slide": 1, "op": "add", "text": f"note {i}"})
            if added.get("ok") is not True:
                pptx_ok = False
                print("pptx add failed", i, added)
        pptx_list = list_backups(deck)
        pptx_hist = pptx_list.get("history") or []
        ok("PPTX 连续批注保存生成 3 条有效历史与 .bak",
           pptx_ok and pathlib.Path(str(deck) + ".bak").is_file()
           and zip_ok(pathlib.Path(str(deck) + ".bak"))
           and pptx_list.get("ok") is True and pptx_list.get("backupValid") is True
           and len(pptx_hist) == 3 and all(h.get("valid") is True for h in pptx_hist)
           and pptx_list.get("invalidCount") == 0, pptx_list)

        # ---------- XLSX：4 次结构原地保存 → history 3 条 ----------
        xlsx = work / "book.xlsx"
        write_xlsx(xlsx)
        xlsx_ok = True
        for width in (11, 12, 13, 14):
            res = call("POST", "/documents/spreadsheet/structure", {
                "path": str(xlsx),
                "edits": [{"op": "columnWidth", "index": 1, "width": width}]})
            if res.get("ok") is not True:
                xlsx_ok = False
                print("xlsx structure failed", width, res)
        xlsx_list = list_backups(xlsx)
        xlsx_hist = xlsx_list.get("history") or []
        ok("XLSX 结构写入原地保存生成 3 条有效历史与 .bak",
           xlsx_ok and pathlib.Path(str(xlsx) + ".bak").is_file()
           and zip_ok(pathlib.Path(str(xlsx) + ".bak"))
           and xlsx_list.get("ok") is True and xlsx_list.get("backupValid") is True
           and len(xlsx_hist) == 3 and all(h.get("valid") is True for h in xlsx_hist)
           and xlsx_list.get("invalidCount") == 0, xlsx_list)

        # ---------- TSV 旧行为：.bak 保留但不建历史 ----------
        if workspace.is_dir():
            legacy_dir = workspace / f"office-backup-legacy-{os.getpid()}"
            legacy_dir.mkdir(parents=True, exist_ok=True)
            tsv = legacy_dir / "legacy.tsv"
            tsv.write_text("a\tb\n1\t2\n", encoding="utf-8")
            rel = str(tsv.relative_to(workspace))
            edited = call("POST", "/diag/tool-chain", {"steps": [{
                "tool": "editDocument",
                "args": {"path": rel, "edits": [{"cell": "A1", "value": "9"}]}}]})
            ok("TSV 保持旧 .bak 行为且不创建历史目录",
               edited.get("ok") is True and pathlib.Path(str(tsv) + ".bak").is_file()
               and not (legacy_dir / ".legacy.tsv.history").exists(), edited)
        else:
            ok("TSV 旧行为（环境无 agent workspace，跳过记录为失败）", False, str(workspace))

        snap = call("GET", "/panel/snapshot?name=officebackuphistory")
        ok("officebackuphistory 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and pathlib.Path(snap.get("path", "")).exists()
           and os.path.getsize(snap.get("path", "")) > 1000, snap)
    finally:
        if legacy_dir is not None:
            shutil.rmtree(legacy_dir, ignore_errors=True)
        shutil.rmtree(work, ignore_errors=True)
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    print("office-backup-history OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
