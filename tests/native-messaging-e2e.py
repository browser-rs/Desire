#!/usr/bin/env python3
"""Native messaging E2E（v0.9.14 ①-1）：全部走桥与本地 fixture，不联网。

覆盖：
  1) 带 nativeMessaging 权限的 fixture 扩展安装后，background 能发现本地 host；
  2) `runtime.sendNativeMessage` 一问一答（4 字节小端长度前缀）；
  3) `runtime.connectNative` 长连接 emoji echo，`disconnect` 后端口关闭；
  4) host 主动退出 → 扩展收到 onDisconnect；
  5) 未声明 nativeMessaging 权限的扩展被宿主拒绝；
  6) `GET /webext/native-hosts` 不泄露可执行文件路径。

前置：封闭实例（`--data-dir`）；脚本只删自己安装的扩展（按响应里的 id）。
用法：python3 tests/native-messaging-e2e.py
"""

import json
import os
import pathlib
import shutil
import stat
import sys
import tempfile
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []
installed_ids = []
temp_root = None


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def bg_eval(plugin_id, js):
    result = call("POST", "/plugins/bg-eval", {"id": plugin_id, "js": js})
    return result.get("result")


def wait_bg(plugin_id, expression, want, timeout=10):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        last = bg_eval(plugin_id, expression)
        if last == want:
            return True, last
        time.sleep(0.25)
    return False, last


def install_extension(name, permissions):
    directory = pathlib.Path(temp_root) / ("ext-" + name.lower().replace(" ", "-"))
    directory.mkdir(parents=True, exist_ok=True)
    (directory / "bg.js").write_text(
        "window.__bgReady = true;\n", encoding="utf-8")
    manifest = {
        "manifest_version": 3,
        "name": name,
        "version": "1.0",
        "permissions": permissions,
        "background": {"service_worker": "bg.js"},
    }
    (directory / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
    result = call("POST", "/plugins/install-msex", {"path": str(directory)})
    if result.get("ok"):
        installed_ids.append(result["id"])
    return result


HOST_SOURCE = r'''#!/usr/bin/python3
import json
import struct
import sys

while True:
    header = sys.stdin.buffer.read(4)
    if len(header) < 4:
        break
    length = struct.unpack('<I', header)[0]
    body = sys.stdin.buffer.read(length)
    try:
        message = json.loads(body)
    except Exception:
        message = {"raw": body.decode('utf-8', 'replace')}
    if isinstance(message, dict) and message.get('exit'):
        break
    reply = json.dumps({'echo': message}).encode('utf-8')
    sys.stdout.buffer.write(struct.pack('<I', len(reply)) + reply)
    sys.stdout.buffer.flush()
'''


def register_host(extension_id):
    host_dir = pathlib.Path(temp_root) / "host"
    host_dir.mkdir(parents=True, exist_ok=True)
    script = host_dir / "echo_host.py"
    script.write_text(HOST_SOURCE, encoding="utf-8")
    script.chmod(script.stat().st_mode | stat.S_IXUSR)
    manifest = {
        "name": "com.desire.echo",
        "description": "Desire native messaging fixture",
        "path": str(script),
        "type": "stdio",
        "allowed_origins": [f"chrome-extension://{extension_id.lower()}/"],
    }
    manifest_path = host_dir / "com.desire.echo.json"
    manifest_path.write_text(json.dumps(manifest), encoding="utf-8")
    return call("POST", "/webext/native/install", {"path": str(manifest_path)})


def main() -> int:
    global temp_root
    guard_single_dev_instance()
    data_dir = instance_data_dir()
    if not data_dir:
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    temp_root = tempfile.mkdtemp(prefix="desire-native-e2e-")

    try:
        granted = install_extension("Native Echo Test", ["nativeMessaging"])
        ok("安装带 nativeMessaging 权限的扩展", granted.get("ok") is True, granted)
        if not granted.get("ok"):
            raise SystemExit(1)
        granted_id = granted["id"]

        ready, _ = wait_bg(granted_id, "typeof chrome !== 'undefined' && !!chrome.runtime", True)
        ok("background 运行时就绪", ready)

        registered = register_host(granted_id)
        ok("登记本地 host manifest", registered.get("ok") is True, registered)
        hosts = call("GET", "/webext/native-hosts")
        names = [h.get("name") for h in hosts.get("hosts", [])]
        ok("bridge 列出 host", "com.desire.echo" in names, names)
        ok("bridge 不泄露可执行文件路径",
           all("path" not in h and "executable" not in h for h in hosts.get("hosts", [])))

        start = (
            "window.__nativeResult='pending';"
            "chrome.runtime.sendNativeMessage('com.desire.echo',{ping:1})"
            ".then(function(r){window.__nativeResult=JSON.stringify(r)})"
            ".catch(function(e){window.__nativeResult='ERR:'+e.message});'started'"
        )
        ok("sendNativeMessage 启动", bg_eval(granted_id, start) == "started")
        sent, value = wait_bg(granted_id, "window.__nativeResult", '{"echo":{"ping":1}}')
        ok("sendNativeMessage 收到 echo", sent, value)

        port_start = (
            "window.__portData='pending';window.__portGone=false;"
            "var p=chrome.runtime.connectNative('com.desire.echo');"
            "p.onMessage.addListener(function(m){window.__portData=JSON.stringify(m);"
            "p.disconnect();});"
            "p.onDisconnect.addListener(function(){window.__portGone=true;});"
            "setTimeout(function(){p.postMessage({hello:'port'})},120);'started'"
        )
        ok("connectNative 启动", bg_eval(granted_id, port_start) == "started")
        port_ok, port_value = wait_bg(granted_id, "window.__portData", '{"echo":{"hello":"port"}}')
        ok("长连接收到 echo", port_ok, port_value)
        gone_after_local, _ = wait_bg(granted_id, "window.__portGone", True)
        ok("主动 disconnect → onDisconnect", gone_after_local)

        exit_start = (
            "window.__exitGone=false;"
            "var q=chrome.runtime.connectNative('com.desire.echo');"
            "q.onDisconnect.addListener(function(){window.__exitGone=true;});"
            "setTimeout(function(){q.postMessage({exit:true})},120);'started'"
        )
        ok("host 退出用例启动", bg_eval(granted_id, exit_start) == "started")
        exited, _ = wait_bg(granted_id, "window.__exitGone", True, timeout=10)
        ok("host 退出 → 扩展收到 onDisconnect", exited)

        denied = install_extension("Native Denied Test", [])
        ok("安装无 nativeMessaging 权限的扩展", denied.get("ok") is True, denied)
        if denied.get("ok"):
            denied_id = denied["id"]
            wait_bg(denied_id, "typeof chrome !== 'undefined' && !!chrome.runtime", True)
            denied_js = (
                "window.__denied='pending';"
                "chrome.runtime.sendNativeMessage('com.desire.echo',{ping:1})"
                ".then(function(){window.__denied='ALLOWED'})"
                ".catch(function(e){window.__denied='ERR:'+e.message});'started'"
            )
            bg_eval(denied_id, denied_js)
            rejected, denied_value = wait_bg(
                denied_id, "window.__denied", "ERR:Extension did not declare the native permission")
            # 宿主错误文案可能带本地化/额外信息：只要求以 ERR: 开头且提到权限。
            if not rejected:
                deadline = time.time() + 5
                while time.time() < deadline:
                    denied_value = bg_eval(denied_id, "window.__denied")
                    if isinstance(denied_value, str) and denied_value.startswith("ERR:"):
                        rejected = "native" in denied_value.lower()
                        break
                    time.sleep(0.25)
            ok("未声明权限 → 拒绝", rejected, denied_value)
    finally:
        for plugin_id in installed_ids:
            try:
                call("POST", "/plugins/remove", {"id": plugin_id})
            except OSError:
                pass
        if temp_root:
            shutil.rmtree(temp_root, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nnative messaging E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
