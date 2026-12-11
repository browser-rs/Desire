#!/usr/bin/env python3
"""WebRTC JS 开关 E2E（v0.9.16 ①-3）。

打开开关 → 新标签主框架/iframe 的 RTCPeerConnection 为 undefined；
关闭 → 恢复 function。只验证 JS 层，不宣称网络 kill switch。

用法：python3 tests/webrtc-toggle-e2e.py
"""
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
PORT = 18881
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def probe():
    result = call("POST", "/execute", {
        "js": "JSON.stringify({main:typeof RTCPeerConnection,"
              "frame:document.documentElement.dataset.frameRtc||''})"
    })
    return result.get("result") or result.get("value") or ""


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-webrtc-"))
    (folder / "index.html").write_text(
        "<html><body><iframe src='/frame.html'></iframe>"
        "<script>window.addEventListener('message',function(e){"
        "document.documentElement.dataset.frameRtc=e.data;});</script>"
        "</body></html>", encoding="utf-8")
    (folder / "frame.html").write_text(
        "<html><body><script>parent.postMessage(typeof RTCPeerConnection,'*');"
        "</script></body></html>", encoding="utf-8")
    server = subprocess.Popen(
        [sys.executable, "-m", "http.server", str(PORT),
         "--directory", str(folder)],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    original = call("GET", "/privacy/webrtc").get("enabled", False)
    try:
        call("POST", "/privacy/webrtc", {"enabled": True})
        call("POST", "/new-tab", {"url": f"http://127.0.0.1:{PORT}/index.html"})
        time.sleep(1.2)
        value = probe()
        ok("开关打开：主框架 undefined", '"main":"undefined"' in value, value)
        ok("开关打开：iframe undefined", '"frame":"undefined"' in value, value)

        call("POST", "/privacy/webrtc", {"enabled": False})
        call("POST", "/new-tab", {"url": f"http://127.0.0.1:{PORT}/index.html"})
        time.sleep(1.2)
        value = probe()
        ok("开关关闭：主框架恢复", '"main":"function"' in value, value)
        ok("开关关闭：iframe 恢复", '"frame":"function"' in value, value)
    finally:
        call("POST", "/privacy/webrtc", {"enabled": original})
        server.terminate()
        try:
            server.wait(timeout=2)
        except Exception:
            pass
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nWebRTC toggle E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
