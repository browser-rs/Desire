#!/usr/bin/env python3
"""下载文件重新定位 E2E（v0.9.39 B-10）。

覆盖：缺失 completed 行按新路径重链（无 hash sizeOnly、记录基线后 verified）；
错文件/截断/目录/符号链接/缺失目标/path-in-use/file-still-present 零修改；
replace=true；/downloads 持久化与重启；快照 PNG。只读目标文件、不联网（仅本机 fixture）。
"""
import hashlib
import http.server
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import (  # noqa: E402
    guard_single_dev_instance, instance_data_dir, dev_bundle, wait_bridge,
)

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
TAG = uuid.uuid4().hex[:8]
BODY_A = (b"Desire-relink-A-v0939-" * 2048) + b"end-A"
BODY_B = (b"Desire-relink-B-v0939-" * 1024) + b"end-B"


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):  # noqa: N802
        body = BODY_B if "b.bin" in self.path else BODY_A
        name = "relink-b.bin" if "b.bin" in self.path else "relink-a.bin"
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


def rows():
    return call("GET", "/downloads").get("downloads") or []


def row_by_id(rid):
    return next((r for r in rows() if r.get("id") == rid), None)


def row_by_source(url):
    return next((r for r in rows() if r.get("source") == url), None)


def wait_completed(url, timeout=20):
    end = time.time() + timeout
    while time.time() < end:
        row = row_by_source(url)
        if row and row.get("state") == "completed" and row.get("path"):
            return row
        time.sleep(0.15)
    return row_by_source(url)


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def main():
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{server.server_address[1]}"
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-relink-", dir=instance_data_dir()))
    rids = []
    try:
        url_a = base + f"/relink-a.bin?a={TAG}"
        url_b = base + f"/relink-b.bin?b={TAG}"
        call("POST", "/new-tab", {"url": url_a})
        row1 = wait_completed(url_a)
        ok("夹具：下载 A 完成并落盘", row1 is not None and os.path.isfile(row1.get("path", "")), row1)
        if not row1:
            return 1
        rid1 = row1["id"]
        rids.append(rid1)
        call("POST", "/new-tab", {"url": url_b})
        row2 = wait_completed(url_b)
        ok("夹具：下载 B 完成并落盘", row2 is not None and os.path.isfile(row2.get("path", "")), row2)
        if not row2:
            return 1
        rid2 = row2["id"]
        rids.append(rid2)
        file1 = pathlib.Path(row1["path"])
        file2 = pathlib.Path(row2["path"])
        ok("下载 A 无 hash 基线且内容完整",
           not row1.get("sha256") and file1.read_bytes() == BODY_A, row1)
        orig_a_sha = sha(file1)

        new1 = work / "moved-a-1.bin"
        shutil.move(str(file1), str(new1))
        ok("移动后原路径缺失", not file1.exists() and new1.exists())

        # path-in-use: row1 old file missing, target is row2's file
        reused = call("POST", "/downloads/relink", {"id": rid1, "path": str(file2)})
        ok("目标已被另一完成条目占用 → path-in-use 且不改行",
           reused.get("ok") is False and reused.get("code") == "path-in-use"
           and row_by_id(rid1).get("path") == str(file1), reused)

        relinked = call("POST", "/downloads/relink", {"id": rid1, "path": str(new1)})
        after = row_by_id(rid1)
        ok("无 hash 基线重链成功 → sizeOnly，更新 path/filename",
           relinked.get("ok") is True and relinked.get("state") == "sizeOnly"
           and relinked.get("path") == str(new1) and relinked.get("filename") == new1.name
           and after.get("path") == str(new1) and after.get("file") == new1.name, relinked)
        ok("重链不改目标文件", sha(new1) == orig_a_sha and new1.read_bytes() == BODY_A)

        verify1 = call("POST", "/downloads/verify", {"id": rid1})
        ok("重链后 B-09 核验可用且为 sizeOnly",
           verify1.get("ok") is True and verify1.get("state") == "sizeOnly", verify1)
        recorded = call("POST", "/downloads/verify", {"id": rid1, "recordBaseline": True})
        ok("重链后可显式记录基线 → verified",
           recorded.get("ok") is True and recorded.get("state") == "verified"
           and recorded.get("baselineRecorded") is True
           and (recorded.get("expected") or {}).get("sha256") == orig_a_sha, recorded)

        new2 = work / "moved-a-2.bin"
        shutil.move(str(new1), str(new2))
        hashed = call("POST", "/downloads/relink", {"id": rid1, "path": str(new2)})
        after2 = row_by_id(rid1)
        ok("有 hash 基线重链同内容 → verified，摘要沿用",
           hashed.get("ok") is True and hashed.get("state") == "verified"
           and hashed.get("sha256") == orig_a_sha
           and after2.get("path") == str(new2) and after2.get("sha256") == orig_a_sha, hashed)

        vault = work / "missing-2.bin"
        shutil.move(str(new2), str(vault))
        bad = work / "bad-same-size.bin"
        bad_bytes = bytearray(BODY_A)
        bad_bytes[0] ^= 0xFF
        bad.write_bytes(bytes(bad_bytes))
        bad_sha = sha(bad)
        digest_bad = call("POST", "/downloads/relink", {"id": rid1, "path": str(bad)})
        ok("同大小异内容 → digest-mismatch 且行/文件不变",
           digest_bad.get("ok") is False and digest_bad.get("code") == "digest-mismatch"
           and row_by_id(rid1).get("path") == str(new2)
           and row_by_id(rid1).get("sha256") == orig_a_sha and sha(bad) == bad_sha, digest_bad)
        short = work / "short.bin"
        short.write_bytes(BODY_A[:-10])
        size_bad = call("POST", "/downloads/relink", {"id": rid1, "path": str(short)})
        ok("截断文件 → size-mismatch 且行不变",
           size_bad.get("ok") is False and size_bad.get("code") == "size-mismatch"
           and row_by_id(rid1).get("path") == str(new2), size_bad)
        missing_target = call("POST", "/downloads/relink", {"id": rid1, "path": str(work / "nope.bin")})
        ok("目标缺失 → target-missing", missing_target.get("code") == "target-missing", missing_target)
        directory = call("POST", "/downloads/relink", {"id": rid1, "path": str(work)})
        ok("目录目标 → not-regular-file", directory.get("code") == "not-regular-file", directory)
        link = work / "link.bin"
        os.symlink(str(short), str(link))
        symlink = call("POST", "/downloads/relink", {"id": rid1, "path": str(link)})
        ok("符号链接目标 → not-regular-file", symlink.get("code") == "not-regular-file", symlink)

        shutil.move(str(vault), str(new2))
        new3 = work / "moved-a-3.bin"
        shutil.copy2(str(new2), str(new3))
        still = call("POST", "/downloads/relink", {"id": rid1, "path": str(new3)})
        ok("旧文件仍存在且未 replace → file-still-present",
           still.get("ok") is False and still.get("code") == "file-still-present"
           and row_by_id(rid1).get("path") == str(new2), still)
        replaced = call("POST", "/downloads/relink", {"id": rid1, "path": str(new3), "replace": True})
        after3 = row_by_id(rid1)
        ok("replace=true 允许覆盖旧路径语义 → verified",
           replaced.get("ok") is True and replaced.get("state") == "verified"
           and after3.get("path") == str(new3) and after3.get("file") == new3.name
           and after3.get("sha256") == orig_a_sha, replaced)

        invalid = call("POST", "/downloads/relink", {"id": "not-a-uuid", "path": str(new3)})
        unknown = call("POST", "/downloads/relink",
                       {"id": "00000000-0000-4000-8000-000000000000", "path": str(new3)})
        missing_arg = call("POST", "/downloads/relink", {"id": rid1})
        ok("非法输入/不存在记录返回稳定错误码",
           invalid.get("code") == "invalid-input"
           and unknown.get("code") == "download-not-found"
           and missing_arg.get("code") == "invalid-input",
           (invalid, unknown, missing_arg))
        ok("目标文件 B 仍未被改动", sha(file2) == hashlib.sha256(BODY_B).hexdigest())

        snap = call("GET", "/panel/snapshot?name=downloadrelink")
        ok("downloadrelink 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and pathlib.Path(snap.get("path", "")).exists(), snap)

        time.sleep(1.3)
        state = call("GET", "/state")["startup"]
        bundle = dev_bundle()
        restarted = subprocess.run(["bash", str(pathlib.Path(__file__).resolve().parent.parent / "tools/launch-hermetic.sh"),
                                    state["dataDir"], "--app", bundle], capture_output=True, text=True, timeout=60)
        ok("重启同一封闭数据目录", restarted.returncode == 0 and wait_bridge(20) is not None)
        persisted = row_by_id(rid1)
        ok("重链后的 path/filename/sha 跨重启持久化",
           persisted is not None and persisted.get("path") == str(new3)
           and persisted.get("file") == new3.name and persisted.get("sha256") == orig_a_sha, persisted)
        startup2 = call("GET", "/state").get("startup", {})
        ok("重启后四项封闭门仍成立",
           startup2.get("dataDir") == state["dataDir"] and startup2.get("prefs") == "isolated"
           and startup2.get("secrets") == "file" and startup2.get("windowFrames") == "blocked")
    finally:
        for rid in rids:
            try:
                call("POST", "/downloads/remove", {"id": rid})
            except Exception:
                pass
        server.shutdown()
        server.server_close()
        shutil.rmtree(work, ignore_errors=True)
    print(f"{sum(1 for _, c in checks if c)}/{len(checks)} passed")
    return 0 if all(c for _, c in checks) else 1


if __name__ == "__main__":
    sys.exit(main())
