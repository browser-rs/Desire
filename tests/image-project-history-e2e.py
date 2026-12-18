#!/usr/bin/env python3
"""ImagePro `.desimage` 多代备份历史 E2E（v0.9.38 I-09）。

覆盖：连续 5 次保存 → .bak 为第 4 版、history 3 份（v0/v1/v2）；
backups 列表/audit historyCount；指定历史版本 confirm 必填；确认恢复后目标=旧版、
当前变 .bak、选中历史保留；损坏历史 manifest 标 invalid 并拒绝；未知 id；
只读列表不改文件；快照 PNG。
用法：python3 tests/image-project-history-e2e.py（run-targeted image-project-history）
前置：封闭实例。不占前台、不联网。
"""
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


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-i09-history-"))
    source_img = work / "source.png"
    project = work / "demo.desimage"
    tabs_before = {t.get("id") for t in (call("GET", "/state").get("tabs") or [])}
    try:
        source_img.write_bytes(png_bytes(8, 8, (30, 120, 200)))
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
        for index, color in enumerate(colors):
            edit(action="fill", color=color)
            time.sleep(0.03)
            saved = edit(action="project", op="save", path=str(project))
            if saved.get("ok") is not True:
                ok(f"第 {index + 1} 次保存成功", False, saved)
                return 1
            version_hashes.append(tree_hash(project))
        ok("连续 5 次保存生成 5 个不同版本树",
           len(set(version_hashes)) == 5 and (project / "manifest.json").is_file(),
           version_hashes)
        backup = pathlib.Path(str(project) + ".bak")
        ok("固定 .bak 仍是最近一次保存的上一版（v4）",
           backup.is_dir() and tree_hash(backup) == version_hashes[3])

        listing = call("POST", "/image/project/backups", {"path": str(project)})
        history = listing.get("history") or []
        ok("backups 列表：ok/backup 有效/3 份历史按时间倒序",
           listing.get("ok") is True and listing.get("backupAvailable") is True
           and listing.get("backupValid") is True
           and len(history) == 3 and listing.get("invalidHistoryCount") == 0
           and all(h.get("valid") is True and str(h.get("id", "")).startswith("backup-")
                   for h in history)
           and [h.get("savedAt") for h in history] == sorted([h.get("savedAt") for h in history], reverse=True),
           listing)
        audit = call("POST", "/image/project/audit", {"path": str(project)})
        ok("audit 报告 historyCount=3/historyInvalidCount=0 且仍只读",
           audit.get("ok") is True and audit.get("historyCount") == 3
           and audit.get("historyInvalidCount") == 0
           and tree_hash(project) == version_hashes[4], audit)
        if len(history) != 3:
            return 1
        expected_order = [version_hashes[2], version_hashes[1], version_hashes[0]]
        history_dir = work / ".demo.desimage.history"
        actual_order = [tree_hash(history_dir / h["id"]) for h in history]
        ok("三份历史目录对应 v3/v2/v1 旧版本树",
           actual_order == expected_order, (actual_order, expected_order))

        target_id = history[-1]["id"]  # oldest = v1 (version_hashes[0])
        restored_hashes_before = tree_hash(project)
        backup_before = tree_hash(backup)
        no_confirm = call("POST", "/image/project/recover",
                          {"path": str(project), "backupID": target_id, "confirm": False})
        ok("指定历史恢复缺 confirm → confirm-required 且不改目标",
           no_confirm.get("ok") is False and no_confirm.get("code") == "confirm-required"
           and tree_hash(project) == restored_hashes_before
           and tree_hash(backup) == backup_before, no_confirm)

        restored = call("POST", "/image/project/recover",
                        {"path": str(project), "backupID": target_id, "confirm": True})
        ok("确认恢复历史版本：ok/source=history/historyID",
           restored.get("ok") is True and restored.get("recovered") is True
           and restored.get("source") == "history"
           and restored.get("historyID") == target_id
           and tree_hash(project) == version_hashes[0], restored)
        ok("恢复时当前目标（v5）保留到 .bak",
           backup.is_dir() and tree_hash(backup) == version_hashes[4], backup_before)
        after = call("POST", "/image/project/backups", {"path": str(project)})
        after_history = after.get("history") or []
        ok("选中的历史条目仍保留且原 .bak（v4）被轮换进历史",
           any(h.get("id") == target_id for h in after_history)
           and tree_hash(history_dir / target_id) == version_hashes[0]
           and any(tree_hash(history_dir / h["id"]) == version_hashes[3] for h in after_history),
           after)

        # 损坏另一历史版本 manifest → 标 invalid 且恢复拒绝，不影响有效恢复结果
        victim = history[0]["id"]  # newest v3 (unless rotated; still present)
        victim_dir = history_dir / victim
        if victim_dir.is_dir():
            (victim_dir / "manifest.json").write_text("{broken")
            damaged = call("POST", "/image/project/backups", {"path": str(project)})
            damaged_rows = {h.get("id"): h for h in damaged.get("history") or []}
            ok("损坏历史 manifest 被标记 invalid 且 invalidHistoryCount 增加",
               damaged_rows.get(victim, {}).get("valid") is False
               and damaged.get("invalidHistoryCount", 0) >= 1, damaged)
            before_bad = tree_hash(project)
            bad = call("POST", "/image/project/recover",
                       {"path": str(project), "backupID": victim, "confirm": True})
            ok("恢复损坏历史版本 → backup-invalid 且目标不变",
               bad.get("ok") is False and bad.get("code") == "backup-invalid"
               and tree_hash(project) == before_bad, bad)
        else:
            ok("找到历史目录用于损坏测试", False, victim)

        unknown = call("POST", "/image/project/recover", {
            "path": str(project), "backupID": "backup-20261218-000000-000-deadbeef",
            "confirm": True})
        ok("未知历史 id → backup-not-found",
           unknown.get("ok") is False and unknown.get("code") == "backup-not-found", unknown)

        snap = call("GET", "/panel/snapshot?name=imageprojecthistory")
        ok("imageprojecthistory 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", ""))
           and os.path.getsize(snap.get("path", "")) > 1000, snap)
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
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
