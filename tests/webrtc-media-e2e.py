#!/usr/bin/env python3
"""WebRTC 媒体捕获闸门 E2E（v0.9.17 ①-2）。

开关打开 → 新标签主框架/iframe 的 getUserMedia/getDisplayMedia 不可配置且
拒绝（NotAllowedError）、enumerateDevices 返回空、RTCPeerConnection undefined；
关闭 → 恢复原生。只验证 JS 层，不宣称网络 kill switch。

用法：python3 tests/webrtc-media-e2e.py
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
PORT = 18884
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
        "js": "JSON.stringify({"
              "gum:String(navigator.mediaDevices.getUserMedia),"
              "gumConfig:(Object.getOwnPropertyDescriptor(navigator.mediaDevices,'getUserMedia')||{}).configurable,"
              "gdm:String(navigator.mediaDevices.getDisplayMedia),"
              "enum:String(navigator.mediaDevices.enumerateDevices),"
              "rtc:typeof RTCPeerConnection,"
              "frame:document.documentElement.dataset.frameGum||''})"
    })
    return result.get("result") or ""


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-webrtc-media-"))
    (folder / "index.html").write_text(
        "<html><body><iframe src='/frame.html'></iframe>"
        "<script>window.addEventListener('message',function(e){"
        "document.documentElement.dataset.frameGum=e.data;});</script>"
        "</body></html>", encoding="utf-8")
    (folder / "frame.html").write_text(
        "<html><body><script>parent.postMessage("
        "String(navigator.mediaDevices.getUserMedia),'*');</script></body></html>",
        encoding="utf-8")
    server = subprocess.Popen(
        [sys.executable, "-m", "http.server", str(PORT), "--directory", str(folder)],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    original = call("GET", "/privacy/webrtc").get("enabled", False)
    try:
        call("POST", "/privacy/webrtc", {"enabled": True})
        call("POST", "/new-tab", {"url": f"http://127.0.0.1:{PORT}/index.html"})
        time.sleep(1.2)
        value = probe()
        ok("主框架 getUserMedia 被替换", "NotAllowedError" in value, value[:300])
        ok("getUserMedia 不可配置", '"gumConfig":false' in value, value[:300])
        ok("getDisplayMedia 被替换", "NotAllowedError" in value.split('"gdm":', 1)[-1],
           value[:300])
        ok("enumerateDevices 返回空", "Promise.resolve([])" in value.split('"enum":', 1)[-1],
           value[:300])
        ok("RTCPeerConnection undefined", '"rtc":"undefined"' in value, value[:300])
        ok("iframe 同样被替换", "NotAllowedError" in (value.split('"frame":', 1)[-1]),
           value[:300])

        call("POST", "/privacy/webrtc", {"enabled": False})
        call("POST", "/new-tab", {"url": f"http://127.0.0.1:{PORT}/index.html"})
        time.sleep(1.2)
        restored = probe()
        ok("关闭后 RTCPeerConnection 恢复", '"rtc":"function"' in restored, restored[:300])
        ok("关闭后无自有 getUserMedia",
           '"gumConfig"' not in restored and "native code" in restored,
           restored[:300])
        ok("关闭后 iframe 恢复", "native code" in restored.split('"frame":', 1)[-1],
           restored[:300])
    finally:
        call("POST", "/privacy/webrtc", {"enabled": original})
        server.terminate()
        try:
            server.wait(timeout=2)
        except Exception:
            pass
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nWebRTC media E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
