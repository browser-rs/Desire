#!/usr/bin/env python3
"""ImagePro `.desimage` 工程预检/链接源收集 E2E（v0.9.36 I-07）。

覆盖：只读 audit 识别健康/变更/缺失链接源与诊断；collect 未确认变更被拒，
确认后生成新工程包、嵌入链接源、回读无 linked 源、源工程/源文件不变；
输出已存在拒绝；快照。
用法：python3 tests/image-project-collect-e2e.py（run-targeted image-project-collect）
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


def sha256(path):
    import hashlib
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 16), b""):
            h.update(chunk)
    return h.hexdigest()


def tree_hash(root):
    root = pathlib.Path(root)
    items = []
    if not root.exists():
        return ""
    for p in sorted(root.rglob("*")):
        if p.is_file():
            items.append(f"{p.relative_to(root)}:{sha256(p)}")
    return "|".join(items)


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-i07-collect-"))
    source_img = work / "linked.png"
    project = work / "demo.desimage"
    packed = work / "packed.desimage"
    tabs_before = {t.get("id") for t in (call("GET", "/state").get("tabs") or [])}
    try:
        source_img.write_bytes(png_bytes(8, 8, (220, 30, 30)))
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

        linked = edit(action="layer", op="smart", mode="link",
                      path=str(source_img), file=str(source_img))
        ok("建立链接智能对象", linked.get("ok") is True and linked.get("kind") == "linked", linked)
        saved = edit(action="project", op="save", path=str(project))
        manifest_file = project / "manifest.json"
        ok("保存为 .desimage 工程包",
           saved.get("ok") is True and manifest_file.is_file()
           and (project / "layers").is_dir(), saved)
        if not manifest_file.is_file():
            return 1
        before_tree = tree_hash(project)

        audit = call("POST", "/image/project/audit", {"path": str(project)})
        ok("健康工程 audit 只读：ok、linked>=1、无错误、不写盘",
           audit.get("ok") is True and audit.get("errors") == 0
           and audit.get("linkedSourceCount", 0) >= 1
           and audit.get("canCollect") is True
           and audit.get("readOnly") is True
           and tree_hash(project) == before_tree, audit)
        missing_p = call("POST", "/image/project/audit", {"path": str(work / "nope.desimage")})
        ok("不存在的工程 → project-not-found",
           missing_p.get("ok") is False and missing_p.get("code") == "project-not-found",
           missing_p)
        bad_pkg = work / "bad.desimage"
        bad_pkg.mkdir()
        bad = call("POST", "/image/project/audit", {"path": str(bad_pkg)})
        ok("缺 manifest → invalid-package",
           bad.get("ok") is False and bad.get("code") == "invalid-package", bad)

        # 修改链接源内容 → audit 报 changed 且要求确认
        source_img.write_bytes(png_bytes(8, 8, (30, 60, 220)))
        source_hash = sha256(source_img)
        changed = call("POST", "/image/project/audit", {"path": str(project)})
        codes = {d.get("code") for d in changed.get("diagnostics") or []}
        ok("链接源变更：audit 标 changed-linked-source / requiresAcceptChanged / canCollect",
           changed.get("ok") is False and "changed-linked-source" in codes
           and changed.get("changedLinkedCount", 0) >= 1
           and changed.get("requiresAcceptChanged") is True
           and changed.get("canCollect") is True
           and tree_hash(project) == before_tree, changed)

        blocked = call("POST", "/image/project/collect", {
            "path": str(project), "output": str(packed), "acceptChanged": False})
        ok("未确认变更时 collect 拒绝 source-changed 且不产输出",
           blocked.get("ok") is False and blocked.get("code") == "source-changed"
           and not packed.exists(), blocked)

        collected = call("POST", "/image/project/collect", {
            "path": str(project), "output": str(packed), "acceptChanged": True})
        ok("确认后 collect 生成新工程包并回读验证",
           collected.get("ok") is True and collected.get("verified") is True
           and packed.is_dir() and (packed / "manifest.json").is_file()
           and collected.get("linkedSourceCount") == 0,
           collected)
        out_audit = call("POST", "/image/project/audit", {"path": str(packed)})
        ok("收集后的新工程 audit：ok、linked=0、embedded>=1",
           out_audit.get("ok") is True and out_audit.get("linkedSourceCount") == 0
           and out_audit.get("embeddedSourceCount", 0) >= 1
           and out_audit.get("errors") == 0, out_audit)
        if not (packed / "manifest.json").is_file():
            return 1
        manifest = json.loads((packed / "manifest.json").read_text(encoding="utf-8"))
        src_kinds = [((l.get("source") or {}).get("kind")) for l in manifest.get("layers") or []
                     if l.get("source")]
        ok("新工程 manifest：链接源已转为 embedded，不再含 linkedPath",
           src_kinds and all(k == "embedded" for k in src_kinds)
           and all(not (l.get("source") or {}).get("linkedPath")
                   for l in manifest.get("layers") or []), src_kinds)

        ok("源工程树与源文件在 collect 后完全未变",
           tree_hash(project) == before_tree and sha256(source_img) == source_hash)
        again = call("POST", "/image/project/collect", {
            "path": str(project), "output": str(packed), "acceptChanged": True})
        ok("输出路径已存在 → output-exists",
           again.get("ok") is False and again.get("code") == "output-exists", again)
        same = call("POST", "/image/project/collect", {
            "path": str(project), "output": str(project), "acceptChanged": True})
        ok("输出不能覆盖源工程 → output-exists",
           same.get("ok") is False and same.get("code") == "output-exists"
           and tree_hash(project) == before_tree, same)

        # 删除链接源 → missing 阻断收集
        source_img.unlink()
        miss_audit = call("POST", "/image/project/audit", {"path": str(project)})
        miss_codes = {d.get("code") for d in miss_audit.get("diagnostics") or []}
        miss_collect = call("POST", "/image/project/collect", {
            "path": str(project), "output": str(work / "missing.desimage"),
            "acceptChanged": True})
        ok("链接源缺失：audit 报 missing-linked-source，collect 阻断同码",
           "missing-linked-source" in miss_codes
           and miss_audit.get("missingLinkedCount", 0) >= 1
           and miss_audit.get("canCollect") is False
           and miss_collect.get("ok") is False
           and miss_collect.get("code") == "missing-linked-source",
           (miss_audit, miss_collect))

        edit(action="project", op="audit", path=str(packed))
        snap = call("GET", "/panel/snapshot?name=imageprojecthealth")
        ok("imageprojecthealth 快照产出 PNG",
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
                        or (tab.get("title") or "") in ("linked.png", "demo.desimage")):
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
