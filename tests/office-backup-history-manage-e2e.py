#!/usr/bin/env python3
"""Office 备份历史清理与历史版本导出 E2E（v0.9.40 O-13）。

覆盖真实 docx 保存产生 3 份历史 → 损坏一份：列表 invalid；delete/clear/export 的
confirm/未知 ID/非法 ID/不支持类型校验；export 有效历史另存（字节一致/zip 有效）与
target/.bak/历史不变；输出等于 target/.bak/历史/目录/符号链接/缺父目录/错扩展拒绝；
output-exists/overwrite=true；clear-invalid 仅清无效；delete 仅删目标条目；restore
仍可用；快照 officebackuphistory。前置：封闭实例，不占前台、不联网。
"""
import hashlib
import json
import pathlib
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


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:420]}"), flush=True)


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


def history_dir(target: pathlib.Path) -> pathlib.Path:
    return target.parent / ("." + target.name + ".history")


def history_ids(target: pathlib.Path):
    d = history_dir(target)
    if not d.is_dir():
        return []
    return sorted(p.name for p in d.iterdir() if p.is_dir())


def entry_file(target: pathlib.Path, eid: str) -> pathlib.Path:
    return history_dir(target) / eid / target.name


def list_backups(target: pathlib.Path):
    return call("POST", "/documents/backups", {"path": str(target)})


def tree_snapshot(target: pathlib.Path):
    out = {}
    for p in [target, pathlib.Path(str(target) + ".bak")]:
        if p.is_file():
            out[str(p)] = sha(p)
    d = history_dir(target)
    if d.is_dir():
        for p in sorted(d.rglob("*")):
            if p.is_file():
                out[str(p)] = sha(p)
    return out


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    data_dir = instance_data_dir()
    if startup.get("prefs") != "isolated" or not data_dir:
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-o13-manage-", dir=data_dir))
    doc = work / "report-o13.docx"
    try:
        ok("四项封闭门", bool(startup.get("dataDir")) and startup.get("prefs") == "isolated"
           and startup.get("secrets") == "file" and startup.get("windowFrames") == "blocked")
        make_docx(doc, "v0")
        saved_ok = True
        for step in range(1, 5):
            res = call("POST", "/documents/docx/edit", {
                "path": str(doc), "paragraph": 1, "value": f"v{step}"})
            if res.get("ok") is not True:
                saved_ok = False
                print("save failed", step, res)
        ids_initial = history_ids(doc)
        ok("DOCX 连续 4 次保存产生 3 份有效历史",
           saved_ok and len(ids_initial) == 3 and zip_ok(doc)
           and pathlib.Path(str(doc) + ".bak").is_file(), ids_initial)
        listed0 = list_backups(doc)
        ok("初始列表 3 条全部有效",
           listed0.get("ok") is True and len(listed0.get("history") or []) == 3
           and listed0.get("invalidCount") == 0, listed0)

        # 损坏一份有效历史：替换为坏 zip
        invalid_id = ids_initial[0]
        entry_file(doc, invalid_id).write_bytes(b"not-a-zip")
        listed1 = list_backups(doc)
        valid_ids = [h.get("id") for h in (listed1.get("history") or [])
                     if h.get("valid") is True]
        ok("损坏一份历史后列表标 invalid（2 有效 1 无效）",
           listed1.get("invalidCount") == 1 and len(valid_ids) == 2
           and any(h.get("id") == invalid_id and h.get("valid") is False
                   for h in listed1.get("history") or []), listed1)
        if len(valid_ids) != 2:
            return 1
        valid_src = entry_file(doc, valid_ids[0])
        source_sha = sha(valid_src)
        source_bytes = valid_src.stat().st_size

        target_sha = sha(doc)
        bak_path = pathlib.Path(str(doc) + ".bak")
        bak_sha = sha(bak_path)
        snap_before = tree_snapshot(doc)

        # ---------- guards: delete / clear / export ----------
        no_confirm_del = call("POST", "/documents/backups/delete",
                              {"path": str(doc), "id": valid_ids[0], "confirm": False})
        bad_id_del = call("POST", "/documents/backups/delete",
                          {"path": str(doc), "id": "not-an-id", "confirm": True})
        unknown_del = call("POST", "/documents/backups/delete", {
            "path": str(doc), "id": "backup-20200101-000000-000-1234abcd", "confirm": True})
        unsupported_del = call("POST", "/documents/backups/delete",
                               {"path": str(work / "note.txt"), "id": valid_ids[0], "confirm": True})
        missing_path_del = call("POST", "/documents/backups/delete",
                                {"path": "", "id": valid_ids[0], "confirm": True})
        ok("delete 缺 confirm/非法 id/未知/不支持类型/空路径错误码",
           no_confirm_del.get("code") == "confirm-required"
           and bad_id_del.get("code") == "invalid-input"
           and unknown_del.get("code") == "history-not-found"
           and unsupported_del.get("code") == "unsupported-type"
           and missing_path_del.get("code") == "invalid-input"
           and tree_snapshot(doc) == snap_before,
           (no_confirm_del, bad_id_del, unknown_del, unsupported_del, missing_path_del))

        no_confirm_clear = call("POST", "/documents/backups/clear-invalid",
                                {"path": str(doc), "confirm": False})
        ok("clear-invalid 缺 confirm → confirm-required 且无效条目仍在",
           no_confirm_clear.get("code") == "confirm-required"
           and entry_file(doc, invalid_id).exists() and tree_snapshot(doc) == snap_before,
           no_confirm_clear)

        bad_export = call("POST", "/documents/backups/export", {
            "path": str(doc), "id": invalid_id, "output": str(work / "bad-out.docx")})
        unknown_export = call("POST", "/documents/backups/export", {
            "path": str(doc), "id": "backup-20200101-000000-000-1234abcd",
            "output": str(work / "unknown-out.docx")})
        badid_export = call("POST", "/documents/backups/export", {
            "path": str(doc), "id": "../../escape", "output": str(work / "badid-out.docx")})
        unsupported_export = call("POST", "/documents/backups/export", {
            "path": str(work / "note.txt"), "id": valid_ids[0],
            "output": str(work / "note-copy.txt")})
        ok("export 无效源/未知 id/非法 id/不支持类型错误码且不输出",
           bad_export.get("code") == "invalid-backup"
           and unknown_export.get("code") == "history-not-found"
           and badid_export.get("code") == "invalid-input"
           and unsupported_export.get("code") == "unsupported-type"
           and not any((work / n).exists() for n in
                       ("bad-out.docx", "unknown-out.docx", "badid-out.docx", "note-copy.txt"))
           and tree_snapshot(doc) == snap_before,
           (bad_export, unknown_export, badid_export, unsupported_export))

        # ---------- export output path guards ----------
        out_dir = work / "folder.docx"
        out_dir.mkdir()
        symlink = work / "link.docx"
        symlink.symlink_to(valid_src)
        guard_cases = {
            "target": str(doc),
            "backup": str(bak_path),
            "history_dir": str(history_dir(doc)),
            "history_child": str(history_dir(doc) / "copy.docx"),
            "wrong_ext": str(work / "copy.pdf"),
            "missing_parent": str(work / "no-such-folder" / "copy.docx"),
            "directory": str(out_dir),
            "symlink": str(symlink),
        }
        guard_codes = {}
        for key, output in guard_cases.items():
            res = call("POST", "/documents/backups/export",
                       {"path": str(doc), "id": valid_ids[0], "output": output})
            guard_codes[key] = res.get("code")
        ok("export 输出路径守卫（target/.bak/历史/子路径/错扩展/缺父目录/目录/符号链接）→ invalid-output",
           all(code == "invalid-output" for code in guard_codes.values()),
           guard_codes)
        ok("路径守卫失败不改变 target/.bak/历史",
           sha(doc) == target_sha and sha(bak_path) == bak_sha
           and tree_snapshot(doc) == snap_before)

        # ---------- export valid ----------
        output = work / "old-version.docx"
        exported = call("POST", "/documents/backups/export", {
            "path": str(doc), "id": valid_ids[0], "output": str(output)})
        ok("export 有效历史成功：字节一致、zip 有效、metadata 正确",
           exported.get("ok") is True and output.is_file()
           and sha(output) == source_sha and output.stat().st_size == source_bytes
           and exported.get("bytes") == source_bytes
           and exported.get("historyID") == valid_ids[0]
           and exported.get("filename") == output.name
           and zip_ok(output), exported)
        ok("export 不触碰 target/.bak/源历史",
           sha(doc) == target_sha and sha(bak_path) == bak_sha
           and tree_snapshot(doc) == snap_before)

        exists = call("POST", "/documents/backups/export", {
            "path": str(doc), "id": valid_ids[0], "output": str(output)})
        ok("export 已存在普通输出未 overwrite → output-exists 且内容不变",
           exists.get("code") == "output-exists" and sha(output) == source_sha, exists)
        output.write_text("placeholder", encoding="utf-8")
        overwritten = call("POST", "/documents/backups/export", {
            "path": str(doc), "id": valid_ids[0], "output": str(output), "overwrite": True})
        ok("export overwrite=true 原子替换为源历史内容",
           overwritten.get("ok") is True and sha(output) == source_sha
           and zip_ok(output), overwritten)

        # ---------- clear-invalid ----------
        cleared = call("POST", "/documents/backups/clear-invalid",
                       {"path": str(doc), "confirm": True})
        listed2 = list_backups(doc)
        ok("clear-invalid 只删无效条目、保留两条有效/目标/.bak",
           cleared.get("ok") is True and cleared.get("removed") == 1
           and cleared.get("removedIDs") == [invalid_id]
           and cleared.get("remaining") == 2 and cleared.get("invalidRemaining") == 0
           and not (history_dir(doc) / invalid_id).exists()
           and all((history_dir(doc) / vid).is_dir() for vid in valid_ids)
           and listed2.get("invalidCount") == 0 and len(listed2.get("history") or []) == 2
           and sha(doc) == target_sha and sha(bak_path) == bak_sha, (cleared, listed2))
        cleared_again = call("POST", "/documents/backups/clear-invalid",
                             {"path": str(doc), "confirm": True})
        ok("无无效条目时 clear-invalid 幂等 removed=0",
           cleared_again.get("ok") is True and cleared_again.get("removed") == 0
           and cleared_again.get("removedIDs") == []
           and cleared_again.get("remaining") == 2, cleared_again)

        # ---------- delete one valid ----------
        deleted = call("POST", "/documents/backups/delete",
                       {"path": str(doc), "id": valid_ids[0], "confirm": True})
        listed3 = list_backups(doc)
        ok("delete 单条有效历史：仅目标目录消失、余下条目/target/.bak 不变",
           deleted.get("ok") is True and deleted.get("deleted") is True
           and deleted.get("historyID") == valid_ids[0]
           and deleted.get("removed") == 1 and deleted.get("remaining") == 1
           and not (history_dir(doc) / valid_ids[0]).exists()
           and (history_dir(doc) / valid_ids[1]).is_dir()
           and len(listed3.get("history") or []) == 1
           and sha(doc) == target_sha and sha(bak_path) == bak_sha, (deleted, listed3))

        # ---------- restore still works ----------
        keeper = valid_ids[1]
        keeper_hash = sha(entry_file(doc, keeper))
        restored = call("POST", "/documents/backups/restore",
                        {"path": str(doc), "id": keeper, "confirm": True})
        ok("删除/清理后既有 restore 仍可用且保留选中历史",
           restored.get("ok") is True and restored.get("restored") is True
           and sha(doc) == keeper_hash
           and entry_file(doc, keeper).is_file()
           and sha(entry_file(doc, keeper)) == keeper_hash, restored)

        snap = call("GET", "/panel/snapshot?name=officebackuphistory")
        ok("officebackuphistory 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and pathlib.Path(snap.get("path", "")).exists(), snap)
    finally:
        shutil.rmtree(work, ignore_errors=True)
    passed = sum(1 for _, cond in checks if cond)
    print(f"{passed}/{len(checks)} passed")
    return 0 if all(cond for _, cond in checks) else 1


if __name__ == "__main__":
    sys.exit(main())
