#!/usr/bin/env python3
"""ImagePro 工程原子保存/备份/恢复 E2E（v0.9.37 I-08）。

覆盖：保存生成新包且无备份；二次保存旧包进 .bak、新目标无陈旧层文件；
失败保存不破坏旧目标；符号链接目标拒绝；损坏目标 recover 需 confirm，
确认后从备份恢复并保留 .corrupt-*；目标缺失中断态恢复；快照 PNG。
用法：python3 tests/image-project-save-e2e.py（run-targeted image-project-save）
前置：封闭实例。不占前台、不联网。
"""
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
    import hashlib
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


def files_set(root):
    root = pathlib.Path(root)
    return {str(p.relative_to(root)) for p in root.rglob("*") if p.is_file()}


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-i08-save-"))
    source_img = work / "source.png"
    project = work / "demo.desimage"
    tabs_before = {t.get("id") for t in (call("GET", "/state").get("tabs") or [])}
    created_ids = []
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

        edit(action="layer", op="add", name="Overlay")
        edit(action="fill", color="#FF0000FF")
        edit(action="layer", op="add", name="Keep")
        edit(action="fill", color="#00FF00FF")
        # 当前 active = Keep；再删除中间层测试陈旧文件清理：先保存一次再看。
        saved1 = edit(action="project", op="save", path=str(project))
        ok("首次保存：ok/verified、无备份、生成新工程包",
           saved1.get("ok") is True and saved1.get("verified") is True
           and saved1.get("path") == str(project)
           and saved1.get("backupPath") is None
           and (project / "manifest.json").is_file()
           and len(files_set(project)) >= 3, saved1)
        if not (project / "manifest.json").is_file():
            return 1
        old_tree = tree_hash(project)
        old_files = files_set(project)
        manifest1 = json.loads((project / "manifest.json").read_text())
        ok("首次工程 manifest 可解码且含 3 层",
           len(manifest1.get("layers") or []) >= 3
           and (project / "layers").is_dir(), manifest1)

        # 删除当前活动层 Keep，再新增一层，二次保存：旧包进入 .bak，新目标无 Keep 的旧文件。
        deleted = edit(action="layer", op="delete")
        added = edit(action="layer", op="add", name="Replacement")
        edit(action="fill", color="#0000FFFF")
        ok("修改工程（删层/加层）", deleted.get("ok") is True and added.get("ok") is True,
           (deleted, added))
        saved2 = edit(action="project", op="save", path=str(project))
        backup = pathlib.Path(str(project) + ".bak")
        ok("二次保存：生成 .bak 且等于旧工程树，新目标无已删层陈旧文件",
           saved2.get("ok") is True and saved2.get("verified") is True
           and backup.is_dir()
           and saved2.get("backupPath") == str(backup)
           and tree_hash(backup) == old_tree
           and tree_hash(project) != old_tree
           and len(manifest1.get("layers") or []) == 3
           and len((json.loads((project / "manifest.json").read_text()).get("layers") or [])) == 3
           and len(files_set(project)) == len(old_files)
           and not any(name.startswith(".demo.desimage.tmp-") for name in os.listdir(work)),
           saved2)

        # 失败保存：父目录只读 → 旧目标字节树不变（如果运行用户对 chmod 不生效则跳过断言说明）
        locked_dir = work / "locked"
        locked_dir.mkdir()
        locked_proj = locked_dir / "locked.desimage"
        first = call("POST", "/image/edit", {
            "session": session, "action": "project", "op": "save", "path": str(locked_proj)})
        locked_tree = tree_hash(locked_proj)
        os.chmod(locked_dir, 0o555)
        try:
            failed_save = call("POST", "/image/edit", {
                "session": session, "action": "project", "op": "save", "path": str(locked_proj)})
            ok("只读父目录保存失败且旧工程不变",
               failed_save.get("ok") is False and failed_save.get("code") in ("save-failed", "swap-failed")
               and tree_hash(locked_proj) == locked_tree and locked_tree != "", failed_save)
        finally:
            os.chmod(locked_dir, 0o755)

        # 符号链接目标拒绝
        link_path = work / "link.desimage"
        os.symlink(str(project), link_path)
        sym_res = call("POST", "/image/edit", {
            "session": session, "action": "project", "op": "save", "path": str(link_path)})
        ok("符号链接目标拒绝 target-symlink",
           sym_res.get("ok") is False and sym_res.get("code") == "target-symlink", sym_res)

        # 损坏目标 + 备份恢复：copy P2+backup 到独立位置
        rec = work / "recover.desimage"
        shutil.copytree(project, rec)
        shutil.copytree(backup, str(rec) + ".bak")
        backup_tree = tree_hash(str(rec) + ".bak")
        # 破坏目标 manifest
        (rec / "manifest.json").write_text("{broken")
        audit = call("POST", "/image/project/audit", {"path": str(rec)})
        ok("损坏工程 audit 报告 backupAvailable/Valid",
           audit.get("ok") is False and audit.get("backupAvailable") is True
           and audit.get("backupValid") is True, audit)
        no_confirm = call("POST", "/image/project/recover", {"path": str(rec), "confirm": False})
        ok("恢复缺 confirm → confirm-required，不改目标",
           no_confirm.get("ok") is False and no_confirm.get("code") == "confirm-required"
           and (rec / "manifest.json").read_text() == "{broken", no_confirm)
        restored = call("POST", "/image/project/recover", {"path": str(rec), "confirm": True})
        ok("确认恢复：从 .bak 恢复目标，损坏目标保留 .corrupt-*",
           restored.get("ok") is True and restored.get("recovered") is True
           and restored.get("backupUsed") is True
           and tree_hash(rec) == backup_tree
           and pathlib.Path(restored.get("corruptPath") or "").exists()
           and not pathlib.Path(str(rec) + ".bak").exists(), restored)
        re_audit = call("POST", "/image/project/audit", {"path": str(rec)})
        ok("恢复后的工程 audit 通过", re_audit.get("ok") is True, re_audit)
        again = call("POST", "/image/project/recover", {"path": str(rec), "confirm": True})
        ok("有效目标 recover 返回 clean 不覆盖",
           again.get("ok") is True and again.get("recovered") is False
           and again.get("state") == "clean", again)

        # 中断态：目标缺失 + 有效 .bak → 恢复
        interrupted = work / "interrupted.desimage"
        shutil.copytree(project, interrupted)
        shutil.copytree(backup, str(interrupted) + ".bak")
        interrupted_backup_tree = tree_hash(str(interrupted) + ".bak")
        shutil.rmtree(interrupted)
        rec2 = call("POST", "/image/project/recover", {"path": str(interrupted), "confirm": True})
        ok("目标缺失中断态恢复成功",
           rec2.get("ok") is True and rec2.get("recovered") is True
           and tree_hash(interrupted) == interrupted_backup_tree, rec2)
        none = call("POST", "/image/project/recover", {
            "path": str(work / "nowhere.desimage"), "confirm": True})
        ok("无目标无备份 → recovery-unavailable",
           none.get("ok") is False and none.get("code") == "recovery-unavailable", none)

        snap = call("GET", "/panel/snapshot?name=imageprojectsave")
        ok("imageprojectsave 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", ""))
           and os.path.getsize(snap.get("path", "")) > 1000, snap)
    finally:
        try:
            for name in ("locked",):
                p = work / name
                if p.exists():
                    os.chmod(p, 0o755)
        except Exception:
            pass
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
