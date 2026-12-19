#!/usr/bin/env python3
"""模型服务档案健康检查 E2E（v0.9.42 A-13）。

loopback 假 OpenAI/Anthropic 端点（200 流式 / 401 / 500 / 慢超时 / 自定义 header）：
建档案 → GET health 未检查 → 显式 check 分类/延迟/角色/stale → 无 key 不发请求 →
响应不含密钥/响应哨兵 → 档案/路由 bytes 不变 → 改配置 stale → 错误码/持久化/快照
modelprofilehealth。封闭实例，不占前台。
"""
import hashlib
import http.server
import json
import pathlib
import shutil
import sys
import tempfile
import threading
import time
import urllib.parse

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok

REQUESTS = []
LOCK = threading.Lock()
RESPONSE_SENTINEL = "SECRET-RESPONSE-SENTINEL-A13"


class FakeAI(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.0"

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length) if length else b""
        try:
            body = json.loads(raw.decode()) if raw else {}
        except Exception:
            body = {}
        with LOCK:
            REQUESTS.append({
                "path": self.path,
                "headers": {k.lower(): v for k, v in self.headers.items()},
                "body": body,
            })
        if self.path.startswith("/slow"):
            time.sleep(2.5)
            self._send(200, b"data: {\"choices\":[{\"delta\":{\"content\":\"late\"}}]}\n\n")
            return
        if self.path.startswith("/unauth"):
            self._send(401, ("{\"error\":\"" + RESPONSE_SENTINEL + "\"}").encode())
            return
        if self.path.startswith("/boom"):
            self._send(500, ("{\"error\":\"" + RESPONSE_SENTINEL + "\"}").encode())
            return
        # 200 stream: first line is enough for AIConnectivity.probeChatOutcome.
        self._send(200, b"data: {\"choices\":[{\"delta\":{\"content\":\"ok\"}}]}\n\n",
                   "text/event-stream")

    def _send(self, status, body, ctype="application/json"):
        try:
            self.send_response(status)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        except Exception:
            pass

    def log_message(self, *args):
        pass


def create_profile(name, endpoint, model="m-ok", key=None, headers=None, api_format=None):
    body = {"name": name, "endpoint": endpoint, "model": model}
    if key is not None:
        body["key"] = key
    if headers:
        body["headers"] = headers
    if api_format:
        body["apiFormat"] = api_format
    res = call("POST", "/ai/profiles", body)
    return res.get("id")


def delete_profile(pid):
    if pid:
        call("POST", "/ai/profiles/delete", {"id": pid})


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), FakeAI)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    port = server.server_port
    base = f"http://127.0.0.1:{port}"
    created = []
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-a13-"))
    try:
        ok_id = create_profile("A13 OK", base + "/ok", "m-ok", "sk-A13-SECRET-OK",
                               {"X-Tenant": "tenant-A13-SECRET"})
        unauth_id = create_profile("A13 Unauth", base + "/unauth", "m-401", "sk-A13-UNAUTH")
        boom_id = create_profile("A13 Boom", base + "/boom", "m-500", "sk-A13-BOOM")
        slow_id = create_profile("A13 Slow", base + "/slow", "m-slow", "sk-A13-SLOW")
        nokey_id = create_profile("A13 NoKey", base + "/ok-nokey", "m-nokey")
        bad_id = create_profile("A13 BadEndpoint", "ftp://invalid.example.com", "m-bad",
                                "sk-A13-BAD")
        created = [ok_id, unauth_id, boom_id, slow_id, nokey_id, bad_id]
        ok("A-13 setup: six profiles created",
           all(created) and len(set(created)) == 6, created)

        before_profiles = call("GET", "/ai/profiles")
        before_routing = call("GET", "/ai/routing")
        before_bypass = call("GET", "/ai/bypass-profile")
        before_fallback = call("GET", "/ai/fallback-profile")
        before_blob = json.dumps([before_profiles, before_routing, before_bypass, before_fallback],
                                 sort_keys=True)

        initial = call("GET", "/ai/profiles/health")
        by_id = {r.get("profileID"): r for r in initial.get("results", [])}
        ok("A-13 GET health: unchecked rows with fingerprint/roles/no network",
           initial.get("ok") is True and len(REQUESTS) == 0
           and by_id.get(ok_id, {}).get("category") == "unchecked"
           and by_id.get(ok_id, {}).get("stale") is False
           and by_id.get(ok_id, {}).get("active") in (False, True)
           and by_id.get(ok_id, {}).get("hasKey") is True
           and by_id.get(nokey_id, {}).get("hasKey") is False
           and by_id.get(ok_id, {}).get("fingerprint"), initial)

        check_req = {"profileIDs": created, "timeoutSeconds": 1}
        t0 = time.time()
        checked = call("POST", "/ai/profiles/health/check", check_req, timeout=30)
        elapsed = time.time() - t0
        rows = {r.get("profileID"): r for r in checked.get("results", [])}
        ok("A-13 check: response ok and checked count",
           checked.get("ok") is True and checked.get("checked") == 6
           and elapsed < 12, checked)
        ok("A-13 check: 200 stream first line → ok + latency",
           rows.get(ok_id, {}).get("category") == "ok"
           and rows.get(ok_id, {}).get("httpStatus") == 200
           and rows.get(ok_id, {}).get("latencyMs", -1) >= 0, rows.get(ok_id))
        ok("A-13 check: 401 → unauthorized, 500 → server-error",
           rows.get(unauth_id, {}).get("category") == "unauthorized"
           and rows.get(unauth_id, {}).get("httpStatus") == 401
           and rows.get(boom_id, {}).get("category") == "server-error"
           and rows.get(boom_id, {}).get("httpStatus") == 500,
           (rows.get(unauth_id), rows.get(boom_id)))
        ok("A-13 check: slow endpoint → timeout",
           rows.get(slow_id, {}).get("category") == "timeout"
           and rows.get(slow_id, {}).get("httpStatus") is None, rows.get(slow_id))
        ok("A-13 check: no key → missing-key without request",
           rows.get(nokey_id, {}).get("category") == "missing-key"
           and rows.get(nokey_id, {}).get("hasKey") is False
           and not any(r["path"].startswith("/ok-nokey") for r in REQUESTS),
           rows.get(nokey_id))
        ok("A-13 check: invalid endpoint → invalid-config without request",
           rows.get(bad_id, {}).get("category") == "invalid-config"
           and not any("invalid.example.com" in r["path"] for r in REQUESTS), rows.get(bad_id))
        ok("A-13 check: request shape/headers correct",
           any(r["path"] == "/ok/chat/completions"
               and r["body"].get("model") == "m-ok"
               and r["body"].get("stream") is True
               and r["body"].get("max_tokens") == 10
               and r["headers"].get("authorization") == "Bearer sk-A13-SECRET-OK"
               and r["headers"].get("x-tenant") == "tenant-A13-SECRET" for r in REQUESTS),
           REQUESTS[:2])
        checked_blob = json.dumps(checked)
        ok("A-13 check: response contains no keys/headers/response body sentinel",
           "sk-A13" not in checked_blob and "A13-SECRET" not in checked_blob
           and "tenant-A13" not in checked_blob and RESPONSE_SENTINEL not in checked_blob,
           checked_blob[:400])
        ok("A-13 check: profiles/routing/binding unchanged",
           json.dumps([call("GET", "/ai/profiles"), call("GET", "/ai/routing"),
                       call("GET", "/ai/bypass-profile"),
                       call("GET", "/ai/fallback-profile")], sort_keys=True) == before_blob)
        after_get = call("GET", "/ai/profiles/health")
        after_rows = {r.get("profileID"): r for r in after_get.get("results", [])}
        ok("A-13 GET health: persisted categories/stale false",
           after_rows.get(ok_id, {}).get("category") == "ok"
           and after_rows.get(ok_id, {}).get("stale") is False, after_rows.get(ok_id))
        health_path = pathlib.Path(data_dir) / "model-health.json"
        health_text = health_path.read_text(encoding="utf-8") if health_path.is_file() else ""
        ok("A-13 persistence: model-health.json exists and contains no secrets/endpoint",
           health_path.is_file() and "sk-A13" not in health_text
           and "A13-SECRET" not in health_text and "127.0.0.1" not in health_text
           and "tenant-A13" not in health_text, health_text[:200])

        # Config change makes old result stale; re-check subset refreshes it.
        updated = call("POST", "/ai/profiles", {"id": ok_id, "endpoint": base + "/ok-updated"})
        stale_get = call("GET", "/ai/profiles/health")
        stale_rows = {r.get("profileID"): r for r in stale_get.get("results", [])}
        ok("A-13 stale: endpoint change marks old snapshot stale",
           updated.get("ok") is True
           and stale_rows.get(ok_id, {}).get("stale") is True
           and stale_rows.get(ok_id, {}).get("category") == "ok", stale_rows.get(ok_id))
        rechecked = call("POST", "/ai/profiles/health/check",
                         {"profileIDs": [ok_id], "timeoutSeconds": 1}, timeout=20)
        rrows = {r.get("profileID"): r for r in rechecked.get("results", [])}
        ok("A-13 recheck: subset refresh clears stale and probes new endpoint",
           rechecked.get("ok") is True and rechecked.get("checked") == 1
           and rrows.get(ok_id, {}).get("category") == "ok"
           and rrows.get(ok_id, {}).get("stale") is False
           and any(r["path"] == "/ok-updated/chat/completions" for r in REQUESTS),
           rrows.get(ok_id))

        unknown = call("POST", "/ai/profiles/health/check",
                       {"profileIDs": ["00000000-0000-4000-8000-000000000000"]})
        ok("A-13 error: unknown profile id → profile-not-found",
           unknown.get("ok") is False and unknown.get("code") == "profile-not-found", unknown)
        empty = call("POST", "/ai/profiles/health/check", {"profileIDs": []})
        ok("A-13 error: empty profileIDs → profiles-empty",
           empty.get("ok") is False and empty.get("code") == "profiles-empty", empty)
        bad_timeout = call("POST", "/ai/profiles/health/check", {"timeoutSeconds": "x"})
        ok("A-13 error: non-number timeout → invalid-input",
           bad_timeout.get("ok") is False and bad_timeout.get("code") == "invalid-input",
           bad_timeout)
        bad_list = call("POST", "/ai/profiles/health/check", {"profileIDs": "not-a-list"})
        ok("A-13 error: malformed profileIDs → invalid-input",
           bad_list.get("ok") is False and bad_list.get("code") == "invalid-input", bad_list)

        delete_profile(boom_id)
        created.remove(boom_id)
        after_delete = call("GET", "/ai/profiles/health")
        ids_after = {r.get("profileID") for r in after_delete.get("results", [])}
        ok("A-13 delete: removed profile leaves health list",
           boom_id not in ids_after and ok_id in ids_after, ids_after)

        snap, png = snapshot_ok("modelprofilehealth")
        ok("A-13 snapshot modelprofilehealth PNG", png, snap)
        return finish()
    finally:
        for pid in created:
            delete_profile(pid)
        server.shutdown()
        server.server_close()
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
