#!/usr/bin/env python3
"""扩展 commands E2E（v0.9.17 ①-2）。

安装带 commands + background 的 .msex → /plugins 回显键/显示 →
POST /plugins/command 派发 → background 收到 commands.onCommand →
未声明命令/禁用插件被拒。

用法：python3 tests/extension-commands-e2e.py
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
        "name": "Command Fixture",
        "version": "1.0",
        "permissions": ["tabs"],
        "background": {"service_worker": "bg.js"},
        "commands": {
            "toggle": {
                "suggested_key": {"mac": "Command+Shift+Y",
                                  "default": "Ctrl+Shift+Y"},
                "description": "Toggle the fixture panel",
            }
        },
    }
    bg = ("chrome.commands.onCommand.addListener(function(name){"
          "globalThis.__cmdLog = (globalThis.__cmdLog || '') + name; });\n"
          "globalThis.__tabsProbe = function(mode) {\n"
          "  if (mode === 'callback') {\n"
          "    globalThis.__tabsQueryResult = null;\n"
          "    var returned = chrome.tabs.query({active:true,currentWindow:true}, function(tabs){\n"
          "      globalThis.__tabsQueryResult = {called:1,count:(tabs||[]).length,"
          "lastError:!!chrome.runtime.lastError};\n"
          "    });\n"
          "    globalThis.__tabsCallbackReturnedUndefined = (returned === undefined);\n"
          "    return 'ok';\n"
          "  }\n"
          "  if (mode === 'promise') {\n"
          "    globalThis.__tabsPromiseCount = null;\n"
          "    chrome.tabs.query({active:true,currentWindow:true}).then(function(tabs){\n"
          "      globalThis.__tabsPromiseCount = (tabs||[]).length; });\n"
          "    return 'ok';\n"
          "  }\n"
          "  if (mode === 'all') {\n"
          "    globalThis.__tabsAll = null;\n"
          "    chrome.tabs.query({}, function(tabs){\n"
          "      globalThis.__tabsAll = (tabs||[]).map(function(t){"
          "return {windowId:t.windowId,status:t.status}; }); });\n"
          "    return 'ok';\n"
          "  }\n"
          "  if (mode === 'error') {\n"
          "    globalThis.__tabsError = null;\n"
          "    chrome.tabs.get(999999999, function(tab){\n"
          "      globalThis.__tabsError = chrome.runtime.lastError"
          " ? chrome.runtime.lastError.message : 'none'; });\n"
          "    return 'ok';\n"
          "  }\n"
          "  if (mode === 'nomatch') {\n"
          "    globalThis.__tabsNoMatch = null;\n"
          "    chrome.tabs.query({url:['https://no-such-host.invalid/*']}, function(tabs){\n"
          "      globalThis.__tabsNoMatch = (tabs||[]).length; });\n"
          "    return 'ok';\n"
          "  }\n"
          "  return 'unknown';\n"
          "};")
    out = folder / "commands-fixture.msex"
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("manifest.json", json.dumps(manifest))
        z.writestr("bg.js", bg)
    return out


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-ext-commands-"))
    plugin_id = None
    try:
        package = make_package(folder)
        installed = call("POST", "/plugins/install-msex",
                         {"path": str(package), "trust": True})
        ok("安装带 commands 的扩展", installed.get("ok") is not False,
           str(installed)[:300])
        time.sleep(0.8)

        plugins = call("GET", "/plugins").get("plugins") or []
        plugin = next((p for p in plugins
                       if p.get("name") == "Command Fixture"), {})
        plugin_id = plugin.get("id")
        ok("插件列表出现", bool(plugin_id), str(plugins)[:400])
        if not plugin_id:
            raise SystemExit(1)
        commands = plugin.get("commands") or []
        ok("回显声明命令", len(commands) == 1 and commands[0].get("name") == "toggle",
           str(plugin)[:400])
        ok("回显规范化键/显示", commands and commands[0].get("key") == "cmd+shift+y"
           and commands[0].get("display") == "⌘⇧Y", str(commands))

        # 先 bg-eval 一次，确保 background 宿主已启动
        call("POST", "/plugins/bg-eval", {"id": plugin_id,
                                          "js": "String(globalThis.__cmdLog || '')"})

        # ---- tabs.query 过滤与回调风格（v0.9.19 ①-4）----
        def bg(js):
            return call("POST", "/plugins/bg-eval",
                        {"id": plugin_id, "js": js}).get("result")

        def bg_json(js):
            raw = bg(js)
            try:
                return json.loads(raw) if raw else None
            except Exception:
                return None

        def probe(mode):
            bg(f"globalThis.__tabsProbe('{mode}')")
            time.sleep(0.45)

        probe("callback")
        result = bg_json("JSON.stringify(globalThis.__tabsQueryResult || null)")
        ok("回调风格：callback 被调用且只回活动标签",
           result == {"called": 1, "count": 1, "lastError": False}, str(result))
        ok("回调风格：传回调时返回 undefined",
           bg("String(globalThis.__tabsCallbackReturnedUndefined)") == "true")

        probe("promise")
        ok("Promise 风格仍可用",
           bg("String(globalThis.__tabsPromiseCount)") == "1",
           bg("String(globalThis.__tabsPromiseCount)"))

        probe("all")
        all_tabs = bg_json("JSON.stringify(globalThis.__tabsAll || null)")
        ok("query({}) 带 windowId/status",
           isinstance(all_tabs, list) and len(all_tabs) >= 1
           and all(isinstance(t.get("windowId"), int) for t in all_tabs)
           and all(t.get("status") in ("loading", "complete") for t in all_tabs),
           str(all_tabs))

        probe("error")
        ok("failed 调用设置 runtime.lastError",
           "no such tab" in (bg("String(globalThis.__tabsError || '')") or ""),
           bg("String(globalThis.__tabsError || '')"))

        probe("nomatch")
        ok("URL 过滤无匹配回空",
           bg("String(globalThis.__tabsNoMatch)") == "0",
           bg("String(globalThis.__tabsNoMatch)"))
        dispatched = call("POST", "/plugins/command",
                          {"id": plugin_id, "command": "toggle"})
        ok("派发命令", dispatched.get("ok") is True, str(dispatched))
        time.sleep(0.5)
        log = call("POST", "/plugins/bg-eval",
                   {"id": plugin_id, "js": "String(globalThis.__cmdLog || '')"})
        ok("background 收到 onCommand", "toggle" in (log.get("result") or ""), str(log))

        call("POST", "/plugins/command", {"id": plugin_id, "command": "toggle"})
        time.sleep(0.4)
        log2 = call("POST", "/plugins/bg-eval",
                    {"id": plugin_id, "js": "String(globalThis.__cmdLog || '')"})
        ok("重复派发累加", (log2.get("result") or "").count("toggle") >= 2, str(log2))

        unknown = call("POST", "/plugins/command",
                       {"id": plugin_id, "command": "not-declared"})
        ok("未声明命令被拒", unknown.get("ok") is False, str(unknown))

        call("POST", "/plugins/setEnabled", {"id": plugin_id, "enabled": False})
        disabled = call("POST", "/plugins/command",
                        {"id": plugin_id, "command": "toggle"})
        ok("禁用插件被拒", disabled.get("ok") is False, str(disabled))
        call("POST", "/plugins/setEnabled", {"id": plugin_id, "enabled": True})
    finally:
        if plugin_id:
            call("POST", "/plugins/remove", {"id": plugin_id})
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\n扩展 commands E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
