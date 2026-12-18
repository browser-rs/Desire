#!/usr/bin/env python3
"""下载库批量重链与缺失记录清理 E2E（v0.9.40 B-11）。

覆盖：目录扫描匹配/多候选/缺失/哈希不符；preview 只读；apply 全量校验原子性/成功更新；
clear-missing confirm/非缺失拒绝/只删历史行不删文件；downloadlibrary 快照。
前置：封闭实例；仅本机 loopback 夹具；不占前台、不触真实 Downloads。
"""
import hashlib
import http.server
import json
import os
import pathlib
import shutil
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
TAG = uuid.uuid4().hex[:8]
BODY_A = (b"Desire-library-A-v0940-" * 900) + b"end-A"
BODY_B = (b"Desire-library-B-v0940-" * 700) + b"end-B"
BODY_C = (b"Desire-library-C-v0940-" * 500) + b"end-C"
BODY_D = (b"Desire-library-D-v0940-" * 600) + b"end-D"
FILES = {
    f"lib-a-{TAG}.bin": BODY_A,
    f"lib-b-{TAG}.bin": BODY_B,
    f"lib-c-{TAG}.bin": BODY_C,
    f"lib-d-{TAG}.bin": BODY_D,
}


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):  # noqa: N802
        name = self.path.split("?", 1)[0].lstrip("/")
        body = FILES.get(name)
        if body is None:
            self.send_response(404)
            self.end_headers()
            return
        self.send_response(200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Disposition", f'attachment; filename="{name}"')
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"), flush=True)


def call(method, path, body=None, timeout=90):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def rows():
    return call("GET", "/downloads").get("downloads") or []


def row_by_id(rid):
    return next((r for r in rows() if r.get("id") == rid), None)


def row_by_source(url):
    return next((r for r in rows() if r.get("source") == url), None)


def wait_completed(url, timeout=25):
    end = time.time() + timeout
    row = None
    while time.time() < end:
        row = row_by_source(url)
        if row and row.get("state") == "completed" and row.get("path"):
            return row
        time.sleep(0.15)
    return row


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    data_dir = startup.get("dataDir") or instance_data_dir() or ""
    if startup.get("prefs") != "isolated" or not data_dir:
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{server.server_address[1]}"
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-b11-", dir=data_dir))
    backup = work / "backup"
    rids = []
    downloaded_paths = []
    try:
        started = []
        for name in FILES:
            url = base + f"/{name}?t={TAG}"
            call("POST", "/new-tab", {"url": url})
            row = wait_completed(url)
            started.append((name, url, row))
        ok("夹具：4 条下载完成并落盘",
           all(r and os.path.isfile(r.get("path", "")) for _, _, r in started),
           [(n, r.get("state") if r else None) for n, _, r in started])
        if not all(r for _, _, r in started):
            return 1
        by_name = {n: r for n, _, r in started}
        rid_a = by_name[f"lib-a-{TAG}.bin"]["id"]
        rid_b = by_name[f"lib-b-{TAG}.bin"]["id"]
        rid_c = by_name[f"lib-c-{TAG}.bin"]["id"]
        rid_d = by_name[f"lib-d-{TAG}.bin"]["id"]
        rids = [rid_a, rid_b, rid_c, rid_d]
        paths = {r["id"]: pathlib.Path(r["path"]) for r in by_name.values()}
        downloaded_paths = [str(p) for p in paths.values()]

        # A/D 记录 SHA 基线；B 保持无基线。
        rec_a = call("POST", "/downloads/verify", {"id": rid_a, "recordBaseline": True})
        rec_d = call("POST", "/downloads/verify", {"id": rid_d, "recordBaseline": True})
        ok("夹具：A/D 记录 SHA-256 基线",
           rec_a.get("ok") is True and rec_a.get("baselineRecorded") is True
           and rec_d.get("ok") is True and rec_d.get("baselineRecorded") is True,
           (rec_a, rec_d))
        row_a = row_by_id(rid_a)
        ok("A 行持久化 sha256", bool(row_a and row_a.get("sha256")), row_a)

        # 移动/删除：A 唯一匹配、B 同名双候选、C 无候选、D 同大小坏内容。
        (backup / "match").mkdir(parents=True)
        (backup / "dup1").mkdir(parents=True)
        (backup / "dup2").mkdir(parents=True)
        (backup / "bad").mkdir(parents=True)
        a_name = paths[rid_a].name
        b_name = paths[rid_b].name
        d_name = paths[rid_d].name
        a_target = backup / "match" / a_name
        b_target1 = backup / "dup1" / b_name
        b_target2 = backup / "dup2" / b_name
        d_bad = backup / "bad" / d_name
        shutil.move(str(paths[rid_a]), str(a_target))
        shutil.move(str(paths[rid_b]), str(b_target1))
        shutil.copy2(str(b_target1), str(b_target2))
        os.remove(paths[rid_c])
        shutil.move(str(paths[rid_d]), str(d_bad))
        bad_bytes = bytearray(BODY_D)
        bad_bytes[0] ^= 0xFF
        d_bad.write_bytes(bytes(bad_bytes))
        before_paths = {r["id"]: r.get("path") for r in rows() if r.get("id") in set(rids)}
        a_sha = sha(a_target)
        b1_sha = sha(b_target1)

        bad_folder = call("POST", "/downloads/library/preview", {
            "folder": str(work / "missing-folder")})
        not_dir = call("POST", "/downloads/library/preview", {"folder": str(a_target)})
        ok("preview 目录错误：folder-not-found / not-directory",
           bad_folder.get("code") == "folder-not-found"
           and not_dir.get("code") == "not-directory", (bad_folder, not_dir))
        no_folder = call("POST", "/downloads/library/preview", {})
        ok("preview 缺 folder → invalid-input", no_folder.get("code") == "invalid-input",
           no_folder)

        preview = call("POST", "/downloads/library/preview", {"folder": str(backup)})
        ok("preview 返回 items/summary",
           preview.get("ok") is True and isinstance(preview.get("items"), list)
           and isinstance(preview.get("summary"), dict), preview)
        items = {i.get("id"): i for i in preview.get("items") or []}
        a_item = items.get(rid_a, {})
        b_item = items.get(rid_b, {})
        c_item = items.get(rid_c, {})
        d_item = items.get(rid_d, {})
        ok("A 唯一匹配且哈希基线 verified",
           a_item.get("state") == "matched" and a_item.get("reason") == "verified"
           and (a_item.get("candidate") or {}).get("path") == str(a_target), a_item)
        ok("B 同名双候选 ambiguous（2 个候选）",
           b_item.get("state") == "ambiguous"
           and len(b_item.get("candidates") or []) == 2, b_item)
        ok("C 无候选 missing", c_item.get("state") == "missing", c_item)
        ok("D 同大小坏内容 invalid/digest-mismatch",
           d_item.get("state") == "invalid" and d_item.get("reason") == "digest-mismatch",
           d_item)
        summ = preview.get("summary") or {}
        ok("summary 分类计数 ≥1 且扫描计数 > 0",
           (summ.get("matched") or 0) >= 1 and (summ.get("ambiguous") or 0) >= 1
           and (summ.get("missing") or 0) >= 1 and (summ.get("invalid") or 0) >= 1
           and (summ.get("scannedFiles") or 0) > 0, summ)
        ok("preview 只读：历史行未变",
           all(row_by_id(rid).get("path") == before_paths.get(rid) for rid in rids))

        # apply 原子性：A 合法 + C 目标不存在 → 整批拒绝 A 零修改。
        atomic_fail = call("POST", "/downloads/library/apply", {
            "mappings": [
                {"id": rid_a, "path": str(a_target)},
                {"id": rid_c, "path": str(work / "nope.bin")},
            ]})
        ok("apply 部分非法 → target-missing 且 A 路径不变",
           atomic_fail.get("ok") is False and atomic_fail.get("code") == "target-missing"
           and row_by_id(rid_a).get("path") == before_paths.get(rid_a), atomic_fail)

        dup_mapping = call("POST", "/downloads/library/apply", {
            "mappings": [
                {"id": rid_a, "path": str(a_target)},
                {"id": rid_a, "path": str(a_target)},
            ]})
        ok("apply 重复 id → invalid-input", dup_mapping.get("code") == "invalid-input",
           dup_mapping)
        bad_digest = call("POST", "/downloads/library/apply", {
            "mappings": [{"id": rid_d, "path": str(d_bad)}]})
        ok("apply D 哈希不符 → digest-mismatch 且行不变",
           bad_digest.get("code") == "digest-mismatch"
           and row_by_id(rid_d).get("path") == before_paths.get(rid_d), bad_digest)

        applied = call("POST", "/downloads/library/apply", {
            "mappings": [
                {"id": rid_a, "path": str(a_target)},
                {"id": rid_b, "path": str(b_target1)},
            ]})
        ok("apply 合法批次成功更新 2 条历史",
           applied.get("ok") is True and applied.get("count") == 2
           and len(applied.get("applied") or []) == 2, applied)
        after_a = row_by_id(rid_a) or {}
        after_b = row_by_id(rid_b) or {}
        applied_states = {r.get("id"): r.get("state") for r in applied.get("applied") or []}
        ok("A/B 历史路径与文件名更新，状态正确",
           after_a.get("path") == str(a_target) and after_a.get("file") == a_target.name
           and applied_states.get(rid_a) == "verified"
           and after_b.get("path") == str(b_target1) and after_b.get("file") == b_target1.name
           and applied_states.get(rid_b) in ("sizeOnly", "noBaseline"),
           (after_a, after_b, applied_states))
        ok("C/D 未改动", row_by_id(rid_c).get("path") == before_paths.get(rid_c)
           and row_by_id(rid_d).get("path") == before_paths.get(rid_d))
        ok("apply 不改磁盘文件：A/B 字节哈希不变",
           sha(a_target) == a_sha and sha(b_target1) == b1_sha
           and sha(b_target2) == b1_sha)
        after_verify = call("POST", "/downloads/verify", {"id": rid_a})
        ok("重链后 B-09 核验仍按基线 verified",
           after_verify.get("ok") is True and after_verify.get("state") == "verified",
           after_verify)
        path_in_use = call("POST", "/downloads/library/apply", {
            "mappings": [{"id": rid_d, "path": str(a_target)}]})
        ok("apply 目标已被另一完成行占用 → path-in-use 且 D 路径不变",
           path_in_use.get("ok") is False and path_in_use.get("code") == "path-in-use"
           and row_by_id(rid_d).get("path") == before_paths.get(rid_d), path_in_use)
        still_present = call("POST", "/downloads/library/apply", {
            "mappings": [{"id": rid_c, "path": str(a_target)}]})
        ok("仍有文件的行不参与重链 → file-still-present/not-missing 前拒绝",
           still_present.get("ok") is False
           and still_present.get("code") in ("file-still-present", "path-in-use"),
           still_present)

        # clear-missing 边界。
        no_confirm = call("POST", "/downloads/library/clear-missing", {"ids": [rid_c]})
        ok("clear-missing 缺 confirm → confirm-required 且行仍在",
           no_confirm.get("code") == "confirm-required" and row_by_id(rid_c) is not None,
           no_confirm)
        not_missing = call("POST", "/downloads/library/clear-missing", {
            "ids": [rid_a], "confirm": True})
        ok("clear-missing 文件仍在行 → not-missing 且不删",
           not_missing.get("code") == "not-missing" and row_by_id(rid_a) is not None,
           not_missing)
        missing_id = str(uuid.uuid4())
        unknown = call("POST", "/downloads/library/clear-missing", {
            "ids": [missing_id], "confirm": True})
        ok("clear-missing 不存在记录 → download-not-found",
           unknown.get("code") == "download-not-found", unknown)
        cleared = call("POST", "/downloads/library/clear-missing", {
            "ids": [rid_c], "confirm": True})
        ok("clear-missing 成功只移除缺失行",
           cleared.get("ok") is True and cleared.get("count") == 1
           and rid_c in (cleared.get("removed") or [])
           and row_by_id(rid_c) is None, cleared)
        ok("clear-missing 不删磁盘文件且其他行保留",
           a_target.is_file() and b_target1.is_file() and b_target2.is_file()
           and row_by_id(rid_a) is not None and row_by_id(rid_b) is not None
           and row_by_id(rid_d) is not None)

        snap = call("GET", "/panel/snapshot?name=downloadlibrary")
        ok("downloadlibrary 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100, snap)
    finally:
        for rid in rids:
            try:
                call("POST", "/downloads/remove", {"id": rid})
            except Exception:
                pass
        for path in downloaded_paths:
            try:
                p = pathlib.Path(path)
                if p.is_file() and str(p).startswith(str(data_dir)):
                    p.unlink()
            except Exception:
                pass
        try:
            shutil.rmtree(work, ignore_errors=True)
        except Exception:
            pass
        server.shutdown()
        server.server_close()

    failed = [label for label, good in checks if not good]
    print(f"\n下载库批量重链 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
