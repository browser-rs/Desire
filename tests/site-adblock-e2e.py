#!/usr/bin/env python3
"""按站点暂停广告拦截 E2E（v0.9.19 ①-3）。

本地夹具页（127.0.0.1）→ 桥设置豁免 → 导航提交后 ContentBlockerStore 记录
"已按豁免应用"（规则表从该 webview 的 controller 摘掉）→ 取消豁免再导航，
记录变为未豁免。全局拦截开关前后不变。真正的"请求是否被拦"依赖 WebKit 规则表
与站点域名，夹具用 127.0.0.1 无法命中真实广告域名——这里验证的是设置持久化、
桥回显与导航提交点的应用链（诊断端点由 ContentBlockerStore 记录）。

用法：python3 tests/site-adblock-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import functools
import http.server
import json
import pathlib
import shutil
import sys
import tempfile
import threading
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
PORT = 8879
HOST = "127.0.0.1"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def serve(folder):
    handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(folder))
    server = http.server.ThreadingHTTPServer(("127.0.0.1", PORT), handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server


def wait_ready(url_fragment, timeout=20):
    deadline = time.time() + timeout
    while time.time() < deadline:
        state = call("GET", "/state")
        tabs = state.get("tabs") or []
        if any(url_fragment in str(tab.get("url", "")) for tab in tabs):
            probe = call("POST", "/execute", {"js": "document.readyState"})
            if str(probe.get("result")) == "complete":
                return True
        time.sleep(0.3)
    return False


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-site-adblock-"))
    (folder / "index.html").write_text(
        "<!doctype html><html><head><title>adblock fixture</title></head>"
        "<body><h1>fixture</h1><img src=\"/banner.png\"><p>body</p></body></html>",
        encoding="utf-8")
    (folder / "banner.png").write_bytes(bytes.fromhex(
        "89504e470d0a1a0a0000000d4948445200000001000000010802000000907753"
        "de0000000c4944415478da63f8cfc000000301010018dd8db00000000049454e44ae426082"))
    server = serve(folder)
    url = f"http://{HOST}:{PORT}/index.html"
    try:
        before = call("GET", "/filters")
        before_enabled = {k: before.get(k) for k in ("enabled", "trackingEnabled", "videoEnabled")}

        set_on = call("POST", "/site-settings/adblock", {"host": HOST, "exempt": True})
        ok("桥设置豁免", set_on.get("ok") is True and set_on.get("exempt") is True,
           str(set_on)[:200])
        echoed = call("GET", f"/site-settings?host={HOST}")
        ok("设置回显豁免", echoed.get("adBlockExempt") is True, str(echoed)[:200])

        # 用新标签打开夹具（同一实例可能刚被其它套件留下查看器标签）。
        call("POST", "/new-tab", {"url": url})
        ok("夹具页就绪", wait_ready(f"{HOST}:{PORT}"))
        time.sleep(0.5)
        status = call("GET", f"/site-settings/adblock/status?host={HOST}")
        ok("导航提交时应用豁免", status.get("applied") is True
           and status.get("exempt") is True, str(status)[:240])

        set_off = call("POST", "/site-settings/adblock", {"host": HOST, "exempt": False})
        ok("桥取消豁免", set_off.get("ok") is True and set_off.get("exempt") is False)
        call("POST", "/navigate", {"url": url + "?again=1"})
        ok("再次导航就绪", wait_ready(f"{HOST}:{PORT}"))
        time.sleep(0.5)
        status = call("GET", f"/site-settings/adblock/status?host={HOST}")
        ok("取消后按未豁免应用", status.get("applied") is False
           and status.get("exempt") is False, str(status)[:240])

        after = call("GET", "/filters")
        after_enabled = {k: after.get(k) for k in before_enabled}
        ok("全局拦截开关不变", before_enabled == after_enabled,
           f"{before_enabled} vs {after_enabled}")
    finally:
        server.shutdown()
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\n按站点广告豁免 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
