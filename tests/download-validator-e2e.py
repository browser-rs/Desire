#!/usr/bin/env python3
"""Rust 下载资源变更 E2E（v0.9.14 ①-2）：ETag 变化 → 丢弃分片从头。

流程：慢速 fixture 下到一半 → 优雅退出 → 服务器换 ETag/内容（同长度）→
同 dataDir 重启 → HEAD 校验发现变化 → 清分片重新下载 → 文件是**新内容**。

前置：封闭实例（脚本会退出并用同一 dataDir 重启）。
用法：python3 tests/download-validator-e2e.py
"""

import hashlib
import http.server
import json
import pathlib
import sys
import threading
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import e2e_guard as guard  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []
state = {"etag": '"v1"', "body": b"a" * (20 * 1024 * 1024), "ranges": []}


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(path, payload=None, timeout=30):
    data = json.dumps(payload).encode() if payload is not None else None
    request = urllib.request.Request(BASE + path, data=data,
                                     headers={"Content-Type": "application/json"})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(request, timeout=timeout) as response:
        return json.load(response)


def rows():
    return call("/downloads", timeout=15).get("downloads") or []


class Fixture(http.server.BaseHTTPRequestHandler):
    def do_HEAD(self):  # noqa: N802
        self.send_response(200)
        self.send_header("ETag", state["etag"])
        self.send_header("Content-Length", str(len(state["body"])))
        self.send_header("Accept-Ranges", "bytes")
        self.end_headers()

    def do_GET(self):  # noqa: N802
        body = state["body"]
        range_header = self.headers.get("Range")
        start, end = 0, len(body) - 1
        if range_header and range_header.startswith("bytes="):
            first, _, last = range_header[6:].partition("-")
            start = int(first)
            end = min(int(last), end) if last else end
            state["ranges"].append(start)
        chunk = body[start:end + 1]
        self.send_response(206 if range_header else 200)
        if range_header:
            self.send_header("Content-Range", f"bytes {start}-{end}/{len(body)}")
        self.send_header("ETag", state["etag"])
        self.send_header("Content-Length", str(len(chunk)))
        self.send_header("Accept-Ranges", "bytes")
        self.end_headers()
        for offset in range(0, len(chunk), 16384):
            try:
                self.wfile.write(chunk[offset:offset + 16384])
                self.wfile.flush()
            except Exception:
                return
            time.sleep(0.05)

    def log_message(self, *args):
        pass


def main() -> int:
    guard.guard_single_dev_instance()
    data_dir = guard.instance_data_dir()
    bundle = guard.dev_bundle()
    if not data_dir or not bundle:
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = f"http://127.0.0.1:{server.server_address[1]}/validator.bin"
    try:
        call("/downloads/start", {"url": url})
        row = None
        for _ in range(80):
            time.sleep(0.3)
            row = next((r for r in rows() if r.get("source") == url), None)
            if row and row.get("bytes", 0) > 500_000:
                break
        ok("第一段下载在跑", row is not None and row.get("bytes", 0) > 500_000, row)
        if not row:
            return 1
        row_id = row["id"]
        time.sleep(2.5)
        ok("退出前仍在下载", row.get("state") == "inProgress",
           next((r for r in rows() if r.get("id") == row_id), row).get("state"))

        guard.quit_dev_instance()
        time.sleep(1)
        state["etag"] = '"v2"'
        state["body"] = b"b" * (5 * 1024 * 1024)
        state["ranges"].clear()
        if not guard.launch_dev_instance(bundle, data_dir):
            ok("重启实例", False)
            return 1
        ok("重启实例", True)

        finished = None
        for _ in range(120):
            time.sleep(0.5)
            finished = next((r for r in rows() if r.get("id") == row_id), None)
            if finished and finished.get("state") in ("completed", "failed"):
                break
        ok("资源变化后重新下载完成",
           finished is not None and finished.get("state") == "completed", finished)
        target = pathlib.Path(data_dir) / "Downloads" / "validator.bin"
        expected = hashlib.sha256(state["body"]).hexdigest()
        actual = hashlib.sha256(target.read_bytes()).hexdigest() if target.is_file() else ""
        ok("文件是新内容（不是旧分片拼接）", actual == expected,
           {"size": target.stat().st_size if target.exists() else 0})
    finally:
        server.shutdown()
    failed = [label for label, passed in checks if not passed]
    print(f"\n下载资源变更 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
