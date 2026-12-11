#!/usr/bin/env python3
"""扩展后台事件唤醒队列 E2E（v0.9.18 ①-1）。

安装带 commands 监听 + 标记的扩展 → 强制 suspend background →
连续派发 3 个命令 → 后台重建并收到全部命令（顺序正确）→ 队列清空。

用法：python3 tests/extension-event-queue-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import json
import pathlib
import shutil
import sys
import tempfile
import time
import urllib.request
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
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


def make_package(folder):
    manifest = {
        "manifest_version": 3,
        "name": "Event Queue Fixture",
        "version": "1.0",
        "background": {"service_worker": "bg.js"},
        "commands": {
            "one": {},
            "two": {},
            "three": {},
        },
    }
    bg = ("chrome.commands.onCommand.addListener(function(name){"
          "globalThis.__cmdLog = (globalThis.__cmdLog || '') + name; });")
    out = folder / "event-queue-fixture.msex"
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("manifest.json", json.dumps(manifest))
        z.writestr("bg.js", bg)
    return out


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-ext-event-queue-"))
    plugin_id = None
    try:
        package = make_package(folder)
        installed = call("POST", "/plugins/install-msex",
                         {"path": str(package), "trust": True})
        ok("安装事件队列扩展", installed.get("ok") is not False, installed)
        time.sleep(0.8)
        plugins = call("GET", "/plugins").get("plugins") or []
        plugin = next((p for p in plugins
                       if p.get("name") == "Event Queue Fixture"), {})
        plugin_id = plugin.get("id")
        ok("插件列表出现", bool(plugin_id), str(plugins)[:300])
        if not plugin_id:
            raise SystemExit(1)

        # 启动宿主并确认监听
        started = call("POST", "/plugins/bg-eval", {
            "id": plugin_id, "js": "String(globalThis.__cmdLog || '')"})
        ok("background 启动", started.get("result") is not None, str(started))

        suspended = call("POST", "/webext/suspend-background",
                         {"id": plugin_id})
        ok("强制休眠 background", suspended.get("ok") is True, suspended)
        pending0 = call("GET", "/webext/pending-events").get("pending") or {}
        ok("休眠后队列为空", pending0.get(plugin_id, 0) == 0, str(pending0))

        for command in ("one", "two", "three"):
            dispatched = call("POST", "/plugins/command",
                              {"id": plugin_id, "command": command})
            ok(f"派发 {command}", dispatched.get("ok") is True, dispatched)

        pending1 = call("GET", "/webext/pending-events").get("pending") or {}
        ok("重建窗口内有待投递事件", pending1.get(plugin_id, 0) >= 1, str(pending1))

        deadline = time.time() + 10
        log = ""
        while time.time() < deadline:
            log = (call("POST", "/plugins/bg-eval", {
                "id": plugin_id, "js": "String(globalThis.__cmdLog || '')"
            }).get("result") or "")
            if "onetwothree" in log:
                break
            time.sleep(0.3)
        ok("重建后按序收到三个命令", "onetwothree" in log, log)

        pending2 = call("GET", "/webext/pending-events").get("pending") or {}
        ok("补投后队列清空", pending2.get(plugin_id, 0) == 0, str(pending2))

        unknown = call("POST", "/plugins/command",
                       {"id": plugin_id, "command": "not-declared"})
        ok("未声明命令仍被拒", unknown.get("ok") is False, unknown)
    finally:
        if plugin_id:
            call("POST", "/plugins/remove", {"id": plugin_id})
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\n扩展事件队列 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
