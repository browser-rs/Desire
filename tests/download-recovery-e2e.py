#!/usr/bin/env python3
"""下载恢复状态 E2E（v0.9.31 B-02）。

本机假 Range 服务器慢分段：活动传输 recoveryPhase/字段、暂停后 paused-resumable 且可续、
立即恢复保持同一下载 ID 与 SHA/字节一致；暂停后取消不复活；临时禁用 sidecar 回退 URLSession
路径再跑一遍暂停→立即恢复（断点回调/登记竞态）并恢复 sidecar。
前置：封闭实例。用法：python3 tests/download-recovery-e2e.py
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
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
BODY = (b"Desire-download-recovery-fixture-" * 131072)  # ~4 MiB

class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):  # noqa: N802
        range_header = self.headers.get("Range")
        start, end = 0, len(BODY) - 1
        if range_header and range_header.startswith("bytes="):
            first, _, last = range_header[6:].partition("-")
            start = int(first)
            end = min(int(last), end) if last else end
        chunk = BODY[start:end + 1]
        self.send_response(206 if range_header else 200)
        if range_header:
            self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end, len(BODY)))
        self.send_header("Content-Length", str(len(chunk)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        for offset in range(0, len(chunk), 16384):
            try:
                self.wfile.write(chunk[offset:offset + 16384])
                self.wfile.flush()
            except Exception:
                return
            time.sleep(0.025)

    def log_message(self, *args):
        pass


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {str(detail)[:320]}"))


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def rows():
    return call("GET", "/downloads").get("downloads") or []


def find_row(row_id=None, source=None):
    for row in rows():
        if row_id is not None and row.get("id") == row_id:
            return row
        if source is not None and row.get("source") == source:
            return row
    return None


def wait_row(predicate, timeout=25.0, interval=0.12):
    end = time.time() + timeout
    last = None
    while time.time() < end:
        last = find_row(row_id=predicate.get("id"), source=predicate.get("source")) if isinstance(predicate, dict) else predicate()
        if last and predicate(last) if callable(predicate) else (last if isinstance(predicate, dict) else None):
            return last
        time.sleep(interval)
    return None


def main() -> int:
    guard_single_dev_instance()
    if (call("GET", "/state").get("startup") or {}).get("prefs") != "isolated":
        print("✗ 需要封闭实例")
        return 2
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{server.server_address[1]}"
    key = (int(time.time()) % 100000)
    url1 = f"{base}/recover-a-{key}.bin"
    url2 = f"{base}/cancel-b-{key}.bin"
    url3 = f"{base}/urlsession-c-{key}.bin"
    created_ids = []
    orig_sidecar = call("GET", "/sidecar/info").get("path") or ""
    sidecar_overridden = False
    try:
        # A：活动 → 暂停（非 transferring）→ 立即恢复（竞态）→ 同 ID 完成 + SHA/内容。
        call("POST", "/downloads/start", {"url": url1})
        active = None
        end = time.time() + 12
        while time.time() < end:
            row = find_row(source=url1)
            if row and row.get("bytes", 0) > 200_000:
                active = row
                break
            time.sleep(0.15)
        ok("活动下载：recoveryPhase=transferring 且字段齐全",
           active is not None and active.get("recoveryPhase") == "transferring"
           and active.get("canResume") is False
           and all(k in active for k in ("keepsPartialBytes", "resumableAfterRestart",
                                         "pendingResume", "hasResumeData", "resumeUnavailable")),
           active)
        if not active:
            return 1
        row_id = active["id"]
        created_ids.append(row_id)
        ok("活动下载：已有字节时 keepsPartialBytes=true", active.get("keepsPartialBytes") is True, active)
        call("POST", "/downloads/pause", {"id": row_id})
        paused = find_row(row_id=row_id)
        ok("暂停：paused-resumable 且保留字节/重启可续",
           paused is not None and paused.get("paused") is True
           and paused.get("recoveryPhase") == "paused-resumable"
           and paused.get("canResume") is True
           and paused.get("resumableAfterRestart") is True
           and paused.get("keepsPartialBytes") is True
           and paused.get("recoveryPhase") != "transferring", paused)
        # 立即恢复：模拟断点未到竞态。
        call("POST", "/downloads/resume", {"id": row_id})
        seen_phases = set()
        completed = None
        end = time.time() + 30
        while time.time() < end:
            row = find_row(row_id=row_id)
            if row:
                seen_phases.add(row.get("recoveryPhase"))
                if row.get("state") == "completed":
                    completed = row
                    break
            time.sleep(0.08)
        ok("立即恢复竞态：最终完成且全程保持同一下载 ID",
           completed is not None and completed.get("id") == row_id
           and len([r for r in rows() if r.get("id") == row_id]) == 1,
           (completed, sorted(x for x in seen_phases if x)))
        ok("完成阶段：completed/canResume=false/keepsPartialBytes=false",
           completed is not None and completed.get("recoveryPhase") == "completed"
           and completed.get("canResume") is False
           and completed.get("keepsPartialBytes") is False, completed)
        expected_sha = hashlib.sha256(BODY).hexdigest()
        ok("恢复完成文件 SHA-256 与源一致",
           completed is not None and completed.get("sha256") == expected_sha,
           (completed or {}).get("sha256"))
        if completed and completed.get("path"):
            data = pathlib.Path(completed["path"]).read_bytes()
            ok("恢复完成文件内容逐字节一致", data == BODY, len(data))
        if completed:
            call("POST", "/downloads/remove", {"id": row_id})

        # C：禁用 sidecar 回退 URLSession 路径（断点回调异步）：暂停→立即恢复
        #    必须显示暂停/等待断点阶段，最终同 ID 完成且内容一致。
        if orig_sidecar:
            call("POST", "/sidecar/override", {"path": "/nonexistent/desire-tools-e2e"})
            sidecar_overridden = True
            call("POST", "/downloads/start", {"url": url3})
            row3 = None
            end = time.time() + 12
            while time.time() < end:
                r = find_row(source=url3)
                if r and r.get("bytes", 0) > 150_000:
                    row3 = r
                    break
                time.sleep(0.04)
            ok("URLSession 路径进入活动传输",
               row3 is not None and row3.get("recoveryPhase") == "transferring", row3)
            if row3:
                id3 = row3["id"]
                created_ids.append(id3)
                call("POST", "/downloads/pause", {"id": id3})
                paused3 = find_row(row_id=id3)
                seen3 = {paused3.get("recoveryPhase")} if paused3 else set()
                call("POST", "/downloads/resume", {"id": id3})
                completed3 = None
                end = time.time() + 30
                while time.time() < end:
                    r = find_row(row_id=id3)
                    if r:
                        seen3.add(r.get("recoveryPhase"))
                        if r.get("state") == "completed":
                            completed3 = r
                            break
                    time.sleep(0.03)
                file3_ok = False
                if completed3 and completed3.get("path"):
                    try:
                        file3_ok = pathlib.Path(completed3["path"]).read_bytes() == BODY
                    except OSError:
                        file3_ok = False
                ok("URLSession 立即恢复：同一下载 ID 完成且字节/文件内容一致",
                   completed3 is not None and completed3.get("id") == id3
                   and completed3.get("bytes") == len(BODY) and file3_ok
                   and len([r for r in rows() if r.get("id") == id3]) == 1,
                   (completed3, sorted(x for x in seen3 if x)))
                pause_phases = {"checkpoint-pending", "paused-resumable",
                                "paused-session-only", "paused-restart-required",
                                "resume-requested"}
                ok("URLSession 暂停/恢复显示真实断点阶段而非假 transferring",
                   paused3 is not None and paused3.get("paused") is True
                   and paused3.get("recoveryPhase") in pause_phases
                   and bool(seen3 & pause_phases),
                   (paused3, sorted(x for x in seen3 if x)))
                if completed3:
                    call("POST", "/downloads/remove", {"id": id3})
                    created_ids.remove(id3)

        # B：暂停/恢复过程中取消：行消失，迟到断点不得复活/新建。
        call("POST", "/downloads/start", {"url": url2})
        row2 = None
        end = time.time() + 12
        while time.time() < end:
            r = find_row(source=url2)
            if r and r.get("bytes", 0) > 150_000:
                row2 = r
                break
            time.sleep(0.12)
        ok("第二个下载进入活动传输", row2 is not None and row2.get("recoveryPhase") == "transferring", row2)
        if row2:
            id2 = row2["id"]
            created_ids.append(id2)
            call("POST", "/downloads/pause", {"id": id2})
            call("POST", "/downloads/resume", {"id": id2})
            call("POST", "/downloads/remove", {"id": id2})
            time.sleep(1.0)
            alive = find_row(row_id=id2)
            rows_for_url = [r for r in rows() if r.get("source") == url2]
            ok("取消/移除后待恢复行不复活、无重复行",
               alive is None and rows_for_url == [], rows_for_url)
            # 清理新生成的孤立行（如果有）。
            for r in rows_for_url:
                created_ids.append(r.get("id"))
                call("POST", "/downloads/remove", {"id": r.get("id")})
        ok("收尾：测试 URL 行已清理",
           not any((r.get("source") or "") in (url1, url2, url3) for r in rows()))
    finally:
        for rid in created_ids:
            try:
                call("POST", "/downloads/remove", {"id": rid})
            except Exception:
                pass
        if sidecar_overridden:
            try:
                restored = call("POST", "/sidecar/override", {"path": orig_sidecar})
                ok("收尾：sidecar 已恢复原路径", restored.get("available") is True, restored)
            except Exception:
                pass
        server.shutdown()
        server.server_close()
    failed = [label for label, passed in checks if not passed]
    print(f"\n下载恢复状态 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
