#!/usr/bin/env python3
"""下载文件完整性基线与核验 E2E（v0.9.38 B-09）。

覆盖：完成下载后首次核验 sizeOnly；显式记录基线后 verified 且 /downloads 保留
sha256；改字节 → digestMismatch；截断 → sizeMismatch；删除 → missing；核验
不改文件；非法 id/不存在 id；快照 PNG。
用法：python3 tests/download-integrity-e2e.py（run-targeted download-integrity）
前置：封闭实例。不占前台、不联网（仅本机假 HTTP）。
"""
import hashlib
import http.server
import json
import os
import pathlib
import sys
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
BODY = (b"Desire-download-integrity-v0938-" * 4096)  # ~124 KiB


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):  # noqa: N802
        self.send_response(200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Disposition", 'attachment; filename="integrity-download.bin"')
        self.send_header("Content-Length", str(len(BODY)))
        self.end_headers()
        self.wfile.write(BODY)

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


def row_by_id(rid):
    for item in call("GET", "/downloads").get("downloads") or []:
        if item.get("id") == rid:
            return item
    return None


def row_by_source(url, filename=None):
    for item in call("GET", "/downloads").get("downloads") or []:
        if item.get("source") == url or (filename and item.get("file") == filename):
            return item
    return None


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = f"http://127.0.0.1:{server.server_address[1]}/integrity-{uuid.uuid4().hex[:8]}.bin"
    rid = None
    file_path = None
    original = BODY
    try:
        started = call("POST", "/new-tab", {"url": url})
        ok("夹具：WebKit 附件下载启动", started.get("ok") is True, started)
        row = None
        end = time.time() + 20
        while time.time() < end:
            row = row_by_source(url, filename="integrity-download.bin")
            if row and row.get("state") == "completed":
                break
            time.sleep(0.15)
        ok("下载完成并落盘", row is not None and row.get("state") == "completed"
           and row.get("path") and os.path.isfile(row["path"]), row)
        if not row or row.get("state") != "completed":
            return 1
        rid = row["id"]
        file_path = pathlib.Path(row["path"])
        ok("下载内容完整且行尚未有 hash 基线", file_path.read_bytes() == original
           and not row.get("sha256"), row)
        original_sha = hashlib.sha256(original).hexdigest()

        first = call("POST", "/downloads/verify", {"id": rid})
        ok("首次核验：无 hash 但字节匹配 → sizeOnly，返回 expected/actual",
           first.get("ok") is True and first.get("state") == "sizeOnly"
           and first.get("baselineRecorded") is False
           and (first.get("expected") or {}).get("bytes") == len(original)
           and (first.get("actual") or {}).get("bytes") == len(original)
           and (first.get("actual") or {}).get("sha256") == original_sha
           and not (first.get("expected") or {}).get("sha256"), first)
        ok("首次核验不改文件", hashlib.sha256(file_path.read_bytes()).hexdigest() == original_sha)

        recorded = call("POST", "/downloads/verify", {"id": rid, "recordBaseline": True})
        ok("显式记录基线：verified、baselineRecorded=true、expected/actual 哈希一致",
           recorded.get("ok") is True and recorded.get("state") == "verified"
           and recorded.get("baselineRecorded") is True
           and (recorded.get("expected") or {}).get("sha256") == original_sha
           and (recorded.get("actual") or {}).get("sha256") == original_sha, recorded)
        after_record = row_by_id(rid)
        ok("基线持久化到下载行（/downloads sha256）",
           after_record is not None and after_record.get("sha256") == original_sha
           and after_record.get("state") == "completed", after_record)

        # 同字节改一字节 → digestMismatch（不写回基线）
        changed = bytearray(original)
        changed[0] = changed[0] ^ 0x01
        file_path.write_bytes(bytes(changed))
        before_check_sha = hashlib.sha256(file_path.read_bytes()).hexdigest()
        digest_bad = call("POST", "/downloads/verify", {"id": rid})
        ok("同字节篡改 → digestMismatch（不自动覆盖基线）",
           digest_bad.get("ok") is True and digest_bad.get("state") == "digestMismatch"
           and digest_bad.get("baselineRecorded") is False
           and (digest_bad.get("expected") or {}).get("sha256") == original_sha
           and (digest_bad.get("actual") or {}).get("sha256") != original_sha, digest_bad)
        ok("核验操作不修改被篡改文件", hashlib.sha256(file_path.read_bytes()).hexdigest() == before_check_sha)
        no_override = call("POST", "/downloads/verify", {"id": rid, "recordBaseline": True})
        ok("已有 hash 时 recordBaseline 不覆盖基线",
           no_override.get("ok") is True and no_override.get("state") == "digestMismatch"
           and no_override.get("baselineRecorded") is False
           and (row_by_id(rid) or {}).get("sha256") == original_sha, no_override)

        # 恢复后截断 → sizeMismatch
        file_path.write_bytes(original[:-10])
        truncated = call("POST", "/downloads/verify", {"id": rid})
        ok("截断文件 → sizeMismatch",
           truncated.get("ok") is True and truncated.get("state") == "sizeMismatch"
           and (truncated.get("actual") or {}).get("bytes") == len(original) - 10, truncated)

        # 删除 → missing；recordBaseline 不保存
        file_path.unlink()
        missing = call("POST", "/downloads/verify", {"id": rid, "recordBaseline": True})
        ok("删除文件 → missing 且 recordBaseline 不记录",
           missing.get("ok") is True and missing.get("state") == "missing"
           and missing.get("baselineRecorded") is False
           and (row_by_id(rid) or {}).get("sha256") == original_sha, missing)

        invalid = call("POST", "/downloads/verify", {"id": "not-a-uuid"})
        unknown = call("POST", "/downloads/verify",
                       {"id": "00000000-0000-4000-8000-000000000000"})
        ok("非法 id → invalid-input；不存在 id → download-not-found",
           invalid.get("ok") is False and invalid.get("code") == "invalid-input"
           and unknown.get("ok") is False and unknown.get("code") == "download-not-found",
           (invalid, unknown))

        snap = call("GET", "/panel/snapshot?name=downloadverify")
        ok("downloadverify 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", ""))
           and os.path.getsize(snap.get("path", "")) > 1000, snap)
    finally:
        if rid:
            call("POST", "/downloads/remove", {"id": rid})
        if file_path and file_path.exists():
            try:
                file_path.unlink()
            except OSError:
                pass
        server.shutdown()
        server.server_close()
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
