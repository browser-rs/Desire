#!/usr/bin/env python3
"""v0.9.13 下载跨退出续传 E2E：在跑（未暂停）→ 退出 → 同 data-dir 重启 → 自动续完。

本地 Range fixture，不联网；会优雅退出并重启当前封闭实例。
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
body = b"r" * (8 * 1024 * 1024)
expected = hashlib.sha256(body).hexdigest()
checks = []
range_starts = []


def call(path, payload=None, timeout=30):
    data = json.dumps(payload).encode() if payload is not None else None
    request = urllib.request.Request(BASE + path, data=data,
                                     headers={"Content-Type": "application/json"})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(request, timeout=timeout) as response:
        return json.load(response)


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def rows():
    return call("/downloads", timeout=15).get("downloads") or []


def row_for(url):
    return next((item for item in rows() if item.get("source") == url), None)


class Fixture(http.server.BaseHTTPRequestHandler):
    def do_GET(self):  # noqa: N802
        range_header = self.headers.get("Range")
        start, end = 0, len(body) - 1
        if range_header and range_header.startswith("bytes="):
            first, _, last = range_header[6:].partition("-")
            start = int(first)
            end = min(int(last), end) if last else end
            range_starts.append(start)
        chunk = body[start:end + 1]
        self.send_response(206 if range_header else 200)
        if range_header:
            self.send_header("Content-Range", f"bytes {start}-{end}/{len(body)}")
        self.send_header("ETag", '"v0913-download-e2e"')
        self.send_header("Last-Modified", "Wed, 01 Jan 2025 00:00:00 GMT")
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(len(chunk)))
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


def main():
    if not guard.guard_single_dev_instance():
        return 2
    startup = guard.state().get("startup") or {}
    data_dir = startup.get("dataDir") or ""
    if not data_dir or startup.get("prefs") != "isolated":
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    bundle = guard.dev_bundle()
    if not bundle:
        print("✗ 找不到开发实例 bundle")
        return 2

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = f"http://127.0.0.1:{server.server_address[1]}/resume.bin"
    try:
        call("/downloads/start", {"url": url})
        row = None
        for _ in range(80):
            time.sleep(0.3)
            row = row_for(url)
            if row and row.get("bytes", 0) > 500_000:
                break
        ok("下载在跑", row is not None and row.get("bytes", 0) > 500_000, row)
        if not row:
            return 1
        row_id = row["id"]
        time.sleep(2.5)  # checkpoint 写盘节流 2s
        ok("退出前未暂停", row_for(url).get("paused") is False, row_for(url))

        guard.quit_dev_instance()
        time.sleep(1)
        if not guard.launch_dev_instance(bundle, data_dir):
            ok("重启实例", False)
            return 1
        ok("重启实例", True)

        resumed = None
        for _ in range(80):
            time.sleep(0.5)
            resumed = next((item for item in rows() if item.get("id") == row_id), None)
            if resumed and resumed.get("state") == "inProgress" and resumed.get("bytes", 0) > 0:
                break
        ok("重启后自动续传", resumed is not None and resumed.get("state") == "inProgress",
           resumed)

        finished = None
        for _ in range(120):
            time.sleep(0.5)
            finished = next((item for item in rows() if item.get("id") == row_id), None)
            if finished and finished.get("state") == "completed":
                break
        ok("续传完成", finished is not None and finished.get("state") == "completed",
           finished)
        target = pathlib.Path(data_dir) / "Downloads" / "resume.bin"
        ok("文件完整", target.is_file() and target.stat().st_size == len(body)
           and hashlib.sha256(target.read_bytes()).hexdigest() == expected,
           {"path": str(target), "size": target.stat().st_size if target.exists() else 0})
        ok("重启后从中途续传（Range 起点 > 0）",
           any(start > 0 for start in range_starts), range_starts[:8])
    finally:
        server.shutdown()
    failed = [name for name, value in checks if not value]
    print(f"\nv0.9.13 下载续传 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
