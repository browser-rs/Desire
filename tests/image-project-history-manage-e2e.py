#!/usr/bin/env python3
"""ImagePro 备份历史管理 E2E（v0.9.39 I-10）：删除/清无效/另存副本。"""
import hashlib
import json
import os
import pathlib
import shutil
import struct
import sys
import tempfile
import time
import urllib.error
import urllib.request
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"), flush=True)


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def png_bytes(width, height, rgb):
    def chunk(tag, data):
        return (struct.pack(">I", len(data)) + tag + data
                + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))
    raw = b"".join(b"\x00" + bytes(rgb) * width for _ in range(height))
    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw))
            + chunk(b"IEND", b""))


def sha(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 16), b""):
            h.update(chunk)
    return h.hexdigest()


def tree_hash(root):
    root = pathlib.Path(root)
    if not root.exists():
        return ""
    items = []
    for p in sorted(root.rglob("*")):
        if p.is_file():
            items.append(f"{p.relative_to(root)}:{sha(p)}")
    return "|".join(items)


def main():
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-i10-manage-"))
    source_img = work / "source.png"
    project = work / "demo.desimage"
    history_dir = work / ".demo.desimage.history"
    backup = pathlib.Path(str(project) + ".bak")
    tabs_before = {t.get("id") for t in (call("GET", "/state").get("tabs") or [])}
    try:
        source_img.write_bytes(png_bytes(8, 8, (40, 80, 160)))
        opened = call("POST", "/open-file", {"path": str(source_img)})
        ok("打开图片进入 ImagePro", opened.get("error") is None, opened)
        session = None
        deadline = time.time() + 25
        while time.time() < deadline:
            st = call("GET", "/image/state")
            for entry in st.get("sessions") or []:
                if pathlib.Path(entry.get("file") or "").resolve() == source_img.resolve():
                    session = entry["id"]
                    break
            if session:
                break
            time.sleep(.3)
        ok("拿到编辑会话", bool(session))
        if not session:
            return 1

        def edit(**body):
            return call("POST", "/image/edit", {"session": session, **body})

        edit(action="layer", op="add", name="Base")
        version_hashes = []
        colors = ["#FF0000FF", "#00FF00FF", "#0000FFFF", "#FFFF00FF", "#FF00FFFF"]
        for color in colors:
            edit(action="fill", color=color)
            time.sleep(0.03)
            saved = edit(action="project", op="save", path=str(project))
            if saved.get("ok") is not True:
                ok("保存工程夹具", False, saved)
                return 1
            version_hashes.append(tree_hash(project))
        listing = call("POST", "/image/project/backups", {"path": str(project)})
        history = listing.get("history") or []
        ok("夹具：5 次保存产生 3 份历史",
           len(history) == 3 and listing.get("invalidHistoryCount") == 0, listing)
        if len(history) < 3:
            return 1
        target_hash = tree_hash(project)
        backup_hash = tree_hash(backup)
        oldest = history[-1]["id"]

        no_confirm = call("POST", "/image/project/backups/delete", {"path": str(project), "backupID": oldest})
        ok("delete 缺 confirm → confirm-required 且不改历史",
           no_confirm.get("code") == "confirm-required"
           and len(call("POST", "/image/project/backups", {"path": str(project)}).get("history") or []) == 3, no_confirm)
        bad_id = call("POST", "/image/project/backups/delete",
                      {"path": str(project), "backupID": "bad-id", "confirm": True})
        missing = call("POST", "/image/project/backups/delete", {
            "path": str(project), "backupID": "backup-20260101-000000-000-1234abcd", "confirm": True})
        ok("delete 非法 id → invalid-input；不存在 → history-not-found",
           bad_id.get("code") == "invalid-input" and missing.get("code") == "history-not-found",
           (bad_id, missing))
        deleted = call("POST", "/image/project/backups/delete",
                       {"path": str(project), "backupID": oldest, "confirm": True})
        after_delete = call("POST", "/image/project/backups", {"path": str(project)}).get("history") or []
        ok("delete 单条成功且只移除目标历史",
           deleted.get("ok") is True and deleted.get("remaining") == 2
           and not (history_dir / oldest).exists() and len(after_delete) == 2
           and tree_hash(project) == target_hash and tree_hash(backup) == backup_hash, deleted)

        # corrupt newest remaining historical version
        victim = after_delete[0]["id"]
        keeper = after_delete[1]["id"]
        victim_dir = history_dir / victim
        manifest = victim_dir / "manifest.json"
        manifest.write_text("{broken")
        damaged = call("POST", "/image/project/backups", {"path": str(project)})
        ok("损坏一份历史后列表标 invalid",
           damaged.get("invalidHistoryCount") == 1 and any(
               h.get("id") == victim and h.get("valid") is False
               for h in damaged.get("history") or []), damaged)

        invalid_export = call("POST", "/image/project/backups/export", {
            "path": str(project), "backupID": victim, "output": str(work / "bad-copy.desimage")})
        ok("export 无效历史版本 → invalid-backup 且不输出",
           invalid_export.get("code") == "invalid-backup"
           and not (work / "bad-copy.desimage").exists(), invalid_export)
        to_target = call("POST", "/image/project/backups/export", {
            "path": str(project), "backupID": keeper, "output": str(project)})
        to_backup = call("POST", "/image/project/backups/export", {
            "path": str(project), "backupID": keeper, "output": str(backup)})
        to_history = call("POST", "/image/project/backups/export", {
            "path": str(project), "backupID": keeper, "output": str(history_dir / "copy.desimage")})
        ok("export 输出到 target/.bak/history 内 → invalid-output",
           to_target.get("code") == "invalid-output" and to_backup.get("code") == "invalid-output"
           and to_history.get("code") == "invalid-output", (to_target, to_backup, to_history))

        output = work / "history-copy.desimage"
        exported = call("POST", "/image/project/backups/export", {
            "path": str(project), "backupID": keeper, "output": str(output)})
        audit_out = call("POST", "/image/project/audit", {"path": str(output)})
        ok("export 有效历史成功且副本审计有效（层/文件回读）",
           exported.get("ok") is True and exported.get("output") == str(output)
           and exported.get("fileCount", 0) > 0
           and audit_out.get("ok") is True and audit_out.get("layerCount", 0) >= 1,
           (exported, audit_out))
        ok("export 不改当前工程/.bak/历史",
           tree_hash(project) == target_hash and tree_hash(backup) == backup_hash
           and (history_dir / keeper).is_dir() and (history_dir / victim).is_dir())

        exists = call("POST", "/image/project/backups/export", {
            "path": str(project), "backupID": keeper, "output": str(output)})
        ok("export 目标已存在且 overwrite=false → output-exists",
           exists.get("code") == "output-exists", exists)
        overwritten = call("POST", "/image/project/backups/export", {
            "path": str(project), "backupID": keeper, "output": str(output), "overwrite": True})
        ok("export overwrite=true 成功覆盖并保持有效",
           overwritten.get("ok") is True
           and call("POST", "/image/project/audit", {"path": str(output)}).get("ok") is True, overwritten)
        export_missing = call("POST", "/image/project/backups/export", {
            "path": str(project), "backupID": "backup-20260101-000000-000-1234abcd",
            "output": str(work / "missing.desimage")})
        ok("export 不存在历史 → history-not-found", export_missing.get("code") == "history-not-found", export_missing)

        clear_no = call("POST", "/image/project/backups/clear-invalid", {"path": str(project)})
        ok("clear-invalid 缺 confirm → confirm-required 且不改",
           clear_no.get("code") == "confirm-required"
           and (history_dir / victim).is_dir(), clear_no)
        cleared = call("POST", "/image/project/backups/clear-invalid",
                       {"path": str(project), "confirm": True})
        remaining = call("POST", "/image/project/backups", {"path": str(project)})
        ok("clear-invalid 只清无效条目并保留有效版本/当前工程/.bak",
           cleared.get("ok") is True and cleared.get("removed") == 1
           and cleared.get("kept") == 1
           and not (history_dir / victim).exists() and (history_dir / keeper).is_dir()
           and remaining.get("invalidHistoryCount") == 0
           and len(remaining.get("history") or []) == 1
           and tree_hash(project) == target_hash and tree_hash(backup) == backup_hash, cleared)

        snap = call("GET", "/panel/snapshot?name=imageprojecthistorymanage")
        ok("imageprojecthistorymanage 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and pathlib.Path(snap.get("path", "")).exists(), snap)
    finally:
        try:
            st = call("GET", "/state")
            for i in range(len(st.get("tabs") or []) - 1, -1, -1):
                tab = (st.get("tabs") or [])[i]
                if tab.get("id") not in tabs_before and (
                        str(work) in (tab.get("url") or "")
                        or (tab.get("title") or "") == "source.png"):
                    call("POST", "/close-tab", {"index": i})
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)
    passed = sum(1 for _, cond in checks if cond)
    print(f"{passed}/{len(checks)} passed")
    return 0 if all(cond for _, cond in checks) else 1


if __name__ == "__main__":
    sys.exit(main())
