#!/usr/bin/env python3
"""周报交付包独立只读核验 E2E（v0.9.38 P-10）。

覆盖：真实导出 pack 校验通过；改字节/缺文件/坏 schema/snapshotID 不一致/
report.json 损坏（manifest 哈希自洽）/md 分叉/符号链接/额外文件 warning/
错误目录；校验不改任何文件；快照 PNG。
用法：python3 tests/promotion-report-pack-verify-e2e.py（run-targeted promotion-report-pack-verify）
前置：封闭实例。不占前台、不联网。
"""
import hashlib
import json
import os
import pathlib
import shutil
import sys
import tempfile
import time
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"), flush=True)


def call(method, path, body=None, timeout=60):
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
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def tree_hash(root):
    root = pathlib.Path(root)
    items = []
    for p in sorted(root.rglob("*")):
        if p.is_file() or p.is_symlink():
            rel = str(p.relative_to(root))
            items.append(f"{rel}:{sha(p) if p.is_file() else 'link'}")
    return "|".join(items)


def codes(payload):
    return {item.get("code") for item in payload.get("issues") or []}


def copy_variant(base, dest):
    shutil.copytree(base, dest)
    return dest


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-p10-verify-"))
    snapshot_ids = []
    try:
        frozen = call("POST", "/promotion/reports/freeze", {"periodDays": 7})
        sid = (frozen.get("snapshot") or {}).get("id")
        ok("夹具：冻结一份周报快照", frozen.get("ok") is True and bool(sid), frozen)
        if not sid:
            return 1
        snapshot_ids.append(sid)
        exported = call("POST", "/promotion/reports/export", {
            "id": sid, "directory": str(work)})
        pack = pathlib.Path(exported.get("folderPath") or "")
        ok("夹具：导出真实交付包", exported.get("ok") is True and (pack / "manifest.json").is_file(),
           exported)
        if not pack.is_dir():
            return 1

        before_tree = tree_hash(pack)
        verified = call("POST", "/promotion/reports/verify-pack", {"directory": str(pack)})
        ok("真实 pack 校验通过：ok/checked=2/error=0/schema/snapshotID",
           verified.get("ok") is True and verified.get("checkedFiles") == 2
           and verified.get("errorCount") == 0 and verified.get("hashMismatchCount") == 0
           and verified.get("sizeMismatchCount") == 0 and verified.get("missingCount") == 0
           and verified.get("schema") == "promotion-report-pack/1"
           and verified.get("snapshotID") == sid
           and verified.get("issues") == [], verified)
        ok("只读核验前后目录全部文件字节与列表不变", tree_hash(pack) == before_tree)

        # 改 report.md 一字节 → hash-mismatch + report-md-mismatch
        v1 = copy_variant(pack, work / "v1")
        md = v1 / "report.md"
        raw = bytearray(md.read_bytes())
        raw[-1] = raw[-1] ^ 0x01
        md.write_bytes(bytes(raw))
        r1 = call("POST", "/promotion/reports/verify-pack", {"directory": str(v1)})
        ok("改 report.md 一字节 → hash-mismatch 且 ok=false",
           r1.get("ok") is False and r1.get("hashMismatchCount") == 1
           and "hash-mismatch" in codes(r1) and "report-md-mismatch" in codes(r1), r1)

        # 缺 report.md → missing-file
        v2 = copy_variant(pack, work / "v2")
        (v2 / "report.md").unlink()
        r2 = call("POST", "/promotion/reports/verify-pack", {"directory": str(v2)})
        ok("缺 report.md → missing-file",
           r2.get("ok") is False and r2.get("missingCount") == 1
           and "missing-file" in codes(r2), r2)

        # 坏 schema → unsupported-schema
        v3 = copy_variant(pack, work / "v3")
        m = json.loads((v3 / "manifest.json").read_text())
        m["schema"] = "promotion-report-pack/99"
        (v3 / "manifest.json").write_text(json.dumps(m))
        r3 = call("POST", "/promotion/reports/verify-pack", {"directory": str(v3)})
        ok("未知 manifest schema → unsupported-schema",
           r3.get("ok") is False and "unsupported-schema" in codes(r3), r3)

        # manifest snapshotID 与 report.json 不一致 → snapshot-mismatch
        v4 = copy_variant(pack, work / "v4")
        m = json.loads((v4 / "manifest.json").read_text())
        m["snapshotID"] = "00000000-0000-4000-8000-000000000000"
        (v4 / "manifest.json").write_text(json.dumps(m))
        r4 = call("POST", "/promotion/reports/verify-pack", {"directory": str(v4)})
        ok("manifest snapshotID 不一致 → snapshot-mismatch",
           r4.get("ok") is False and "snapshot-mismatch" in codes(r4), r4)

        # report.json 损坏且 manifest 哈希自洽 → snapshot-invalid
        v5 = copy_variant(pack, work / "v5")
        bad = b"{broken"
        (v5 / "report.json").write_bytes(bad)
        m = json.loads((v5 / "manifest.json").read_text())
        for f in m.get("files") or []:
            if f.get("path") == "report.json":
                f["bytes"] = len(bad)
                f["sha256"] = hashlib.sha256(bad).hexdigest()
        (v5 / "manifest.json").write_text(json.dumps(m))
        r5 = call("POST", "/promotion/reports/verify-pack", {"directory": str(v5)})
        ok("report.json 损坏（manifest 哈希自洽）→ snapshot-invalid",
           r5.get("ok") is False and r5.get("hashMismatchCount") == 0
           and "snapshot-invalid" in codes(r5), r5)

        # md 与 report.json 分叉但 manifest 自洽 → report-md-mismatch
        v6 = copy_variant(pack, work / "v6")
        other = b"different markdown body"
        (v6 / "report.md").write_bytes(other)
        m = json.loads((v6 / "manifest.json").read_text())
        for f in m.get("files") or []:
            if f.get("path") == "report.md":
                f["bytes"] = len(other)
                f["sha256"] = hashlib.sha256(other).hexdigest()
        (v6 / "manifest.json").write_text(json.dumps(m))
        r6 = call("POST", "/promotion/reports/verify-pack", {"directory": str(v6)})
        ok("report.md 与 report.json 分叉 → report-md-mismatch 且无 hash-mismatch",
           r6.get("ok") is False and r6.get("hashMismatchCount") == 0
           and "report-md-mismatch" in codes(r6), r6)

        # 符号链接 report.md → unsafe-path
        v7 = copy_variant(pack, work / "v7")
        (v7 / "report.md").unlink()
        os.symlink(str(pack / "report.md"), str(v7 / "report.md"))
        r7 = call("POST", "/promotion/reports/verify-pack", {"directory": str(v7)})
        ok("report.md 为符号链接 → unsafe-path",
           r7.get("ok") is False and "unsafe-path" in codes(r7), r7)

        # 额外文件仅 warning 且不阻断 ok
        v8 = copy_variant(pack, work / "v8")
        (v8 / "README.md").write_text("note")
        r8 = call("POST", "/promotion/reports/verify-pack", {"directory": str(v8)})
        ok("额外 README.md 仅 warning，ok=true",
           r8.get("ok") is True and r8.get("warningCount") == 1
           and "unexpected-file" in codes(r8), r8)

        # 缺 manifest / 非法目录 / 缺参数
        v9 = work / "v9"
        v9.mkdir()
        r9 = call("POST", "/promotion/reports/verify-pack", {"directory": str(v9)})
        missing_dir = call("POST", "/promotion/reports/verify-pack",
                           {"directory": str(work / "nope")})
        missing_arg = call("POST", "/promotion/reports/verify-pack", {})
        ok("缺 manifest → manifest-not-found；不存在目录 → not-found；缺参数 → invalid-input",
           r9.get("ok") is False and r9.get("code") == "manifest-not-found"
           and missing_dir.get("code") == "not-found"
           and missing_arg.get("code") == "invalid-input",
           (r9, missing_dir, missing_arg))

        snap = call("GET", "/panel/snapshot?name=promotionreportverify")
        ok("promotionreportverify 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", ""))
           and os.path.getsize(snap.get("path", "")) > 1000, snap)
    finally:
        for sid in snapshot_ids:
            call("POST", "/promotion/reports/delete", {"id": sid})
        shutil.rmtree(work, ignore_errors=True)
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
