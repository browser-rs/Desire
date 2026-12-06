#!/usr/bin/env python3
"""下载跨重启续传 E2E（v0.8.98）：暂停 → 退出 → 同 dataDir 重启 → 恢复 → 校验。

前置：应用以 --automation 运行（封闭实例；脚本会读取 /state.startup.dataDir）。
脚本会经桥退出实例，再用 tools/launch-hermetic.sh <dataDir> 重启同一个实例。
不联网、不占前台。用法：python3 tests/download-resume-e2e.py
"""
import hashlib
import http.server
import json
import os
import subprocess
import sys
import threading
import time
import urllib.request

BASE = os.environ.get("DESIRE_BASE", "http://127.0.0.1:8799")
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
res = []
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def call(path, payload=None, timeout=30):
    data = json.dumps(payload).encode() if payload is not None else None
    request = urllib.request.Request(BASE + path, data=data,
                                     headers={"Content-Type": "application/json"})
    with opener.open(request, timeout=timeout) as response:
        return json.load(response)


def check(name, ok, detail=""):
    res.append((name, bool(ok)))
    print(("PASS " if ok else "FAIL ") + name + (" — " + str(detail) if detail else ""))


def wait_bridge(timeout=60):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            with opener.open(BASE + "/state", timeout=2) as response:
                state = json.load(response)
            if state.get("tabs") is not None:
                return state
        except Exception:
            pass
        time.sleep(0.5)
    return None


def main():
    state = wait_bridge(10)
    if state is None:
        print("app is not running with --automation")
        return 2
    startup = state.get("startup") or {}
    data_dir = startup.get("dataDir") or ""
    if not data_dir or startup.get("prefs") != "isolated":
        print("refusing: not a hermetic instance (startup=%r)" % startup)
        return 2

    body = b"r" * (4 * 1024 * 1024)
    expected_sha = hashlib.sha256(body).hexdigest()

    class Fixture(http.server.BaseHTTPRequestHandler):
        def do_GET(self):  # noqa: N802
            range_header = self.headers.get("Range")
            start, end = 0, len(body) - 1
            if range_header and range_header.startswith("bytes="):
                first, _, last = range_header[6:].partition("-")
                start = int(first)
                end = min(int(last), end) if last else end
            chunk = body[start:end + 1]
            self.send_response(206 if range_header else 200)
            if range_header:
                self.send_header("Content-Range",
                                 "bytes %d-%d/%d" % (start, end, len(body)))
            self.send_header("Content-Length", str(len(chunk)))
            self.end_headers()
            for piece in [chunk[i:i + 16384] for i in range(0, len(chunk), 16384)]:
                try:
                    self.wfile.write(piece)
                    self.wfile.flush()
                except Exception:
                    return
                time.sleep(0.03)

        def log_message(self, *args):  # noqa: D401
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = "http://127.0.0.1:%d/slow.bin" % server.server_address[1]
    row_id = None
    try:
        call("/downloads/schedule", {"url": url, "inSeconds": 0}, timeout=15)
        row = None
        for _ in range(60):
            time.sleep(0.4)
            rows = call("/downloads", timeout=15).get("downloads") or []
            row = next((item for item in rows if item.get("source") == url), None)
            if row and row.get("bytes", 0) > 300_000:
                break
        check("下载进行中", row is not None and row.get("state") == "inProgress", row)
        if not row:
            return 1
        row_id = row["id"]
        call("/downloads/pause", {"id": row_id}, timeout=15)
        time.sleep(1.5)  # 让暂停落盘（checkpoint 同步写、历史 500ms 防抖）
        row = next((item for item in call("/downloads").get("downloads") or []
                    if item.get("id") == row_id), None)
        check("已暂停", row is not None and row.get("paused") is True, row)
        paused_bytes = (row or {}).get("bytes", 0)
        check("暂停时有进度", paused_bytes > 0, paused_bytes)

        try:
            call("/app/quit", {}, timeout=10)
        except Exception:
            pass  # 连接在退出时被关闭是正常的
        deadline = time.time() + 30
        while time.time() < deadline:
            try:
                opener.open(BASE + "/state", timeout=1).read()
            except Exception:
                break
            time.sleep(0.3)
        subprocess.run(["bash", os.path.join(ROOT, "tools/launch-hermetic.sh"), data_dir],
                       capture_output=True, timeout=120)
        state = wait_bridge(60)
        check("实例已重启", state is not None, state is not None)

        row = None
        for _ in range(20):
            rows = call("/downloads", timeout=15).get("downloads") or []
            row = next((item for item in rows if item.get("id") == row_id), None)
            if row:
                break
            time.sleep(0.5)
        check("重启后暂停行还在", row is not None and row.get("paused") is True, row)
        if not row:
            return 1

        call("/downloads/resume", {"id": row_id}, timeout=15)
        min_seen = paused_bytes
        completed = None
        for _ in range(100):
            time.sleep(0.3)
            current = next((item for item in call("/downloads").get("downloads") or []
                            if item.get("id") == row_id), None)
            if current:
                min_seen = min(min_seen, current.get("bytes", 0))
                if current.get("state") == "completed":
                    completed = current
                    break
        # 允许一拍的抖动，但不允许回到 0（回到 0 = 从头下了）。
        check("恢复后字节未回到 0（从断点继续）",
              min_seen >= paused_bytes - 16 * 1024, (paused_bytes, min_seen))
        check("完成后 SHA-256 一致",
              completed is not None and completed.get("sha256") == expected_sha,
              (completed or {}).get("sha256"))
        if completed and completed.get("path"):
            with open(completed["path"], "rb") as handle:
                check("文件内容一致", handle.read() == body)
            call("/downloads/remove", {"id": row_id}, timeout=15)
    finally:
        server.shutdown()

    failed = [item for item in res if not item[1]]
    print("\nRESULT %d/%d" % (len(res) - len(failed), len(res)))
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
