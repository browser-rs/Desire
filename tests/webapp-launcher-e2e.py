#!/usr/bin/env python3
"""网页应用启动器 E2E（v0.8.95 件 2）。

封闭实例（后台）上：装一个网页应用 → 装启动器 → 检查 .app 结构与脚本 →
执行启动器（已运行实例经 `desire://webapp/<id>` 打开应用窗）→ 移除启动器 →
冷启动路径（quit 后 `open -a <开发构建> <url> --args --data-dir=… --automation`）。
绝不动 /Applications，也不写用户的 ~/Applications（封闭实例落 `<dataDir>/Launchers`）。

用法：python3 tests/webapp-launcher-e2e.py [--keep]
"""

import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[1]
BRIDGE = "http://127.0.0.1:8799"
ISOLATED_PREFS = "me.siwi.Desire.automation"


def http(method, url, body=None, timeout=30):
    data = None
    headers = {}
    if body is not None:
        data = json.dumps(body).encode()
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def bridge(method, path, body=None, timeout=60):
    return http(method, BRIDGE + path, body, timeout)


def wait_bridge(data_dir, timeout=60):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            state = bridge("GET", "/state", timeout=2)
            if (state.get("startup") or {}).get("dataDir") == data_dir:
                return state
        except Exception:  # noqa: BLE001
            pass
        time.sleep(0.4)
    raise RuntimeError(f"bridge did not come up for {data_dir}")


def wait_condition(label, fn, timeout=20, interval=0.5):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        last = fn()
        if last:
            return last
        time.sleep(interval)
    raise AssertionError(f"{label} timed out (last={last!r})")


def quit_app():
    try:
        bridge("POST", "/app/quit", {}, timeout=5)
    except Exception:  # noqa: BLE001
        pass
    deadline = time.time() + 20
    while time.time() < deadline:
        try:
            bridge("GET", "/state", timeout=1)
        except Exception:  # noqa: BLE001
            return
        time.sleep(0.3)
    raise RuntimeError("app did not quit")


def web_app_row(app_id):
    apps = bridge("GET", "/webapps").get("apps") or []
    return next((a for a in apps if a.get("id") == app_id), {})


def launch_fresh():
    out = subprocess.run([str(ROOT / "tools/launch-hermetic.sh"), "--fresh"],
                         capture_output=True, text=True, check=True).stdout
    data_dir = None
    for line in out.splitlines():
        if line.startswith("dataDir:"):
            data_dir = line.split(":", 1)[1].strip()
    if not data_dir:
        raise RuntimeError(f"cannot parse dataDir from launcher output: {out}")
    wait_bridge(data_dir)
    return data_dir


def main():
    keep = "--keep" in sys.argv
    checks = []

    def check(name, condition, detail=""):
        checks.append((name, bool(condition)))
        print(("✓ " if condition else "✗ ") + name + (f"  {detail}" if detail and not condition else ""))

    data_dir = launch_fresh()
    try:
        state = bridge("GET", "/state")
        startup = state.get("startup") or {}
        check("封闭实例四项齐全",
              startup.get("dataDir") == data_dir and startup.get("prefs") == "isolated"
              and startup.get("secrets") == "file" and startup.get("windowFrames") == "blocked",
              str(startup))

        created = bridge("POST", "/webapps/add",
                         {"url": "https://example.com/launcher-e2e", "name": "Launcher E2E"})
        app_id = (created.get("app") or {}).get("id")
        check("建网页应用", bool(app_id), str(created))
        if not app_id:
            return 1

        installed = bridge("POST", "/webapps/launcher", {"id": app_id, "action": "install"})
        path = installed.get("path") or ""
        check("装启动器", installed.get("ok") is True and path.endswith(".app"), str(installed))
        check("启动器落 dataDir（不写用户 Applications）",
              path.startswith(data_dir + "/Launchers/"), path)
        bundle = pathlib.Path(path)
        executable = bundle / "Contents/MacOS/Open"
        icon = bundle / "Contents/Resources/AppIcon.icns"
        check("包结构：Info.plist", (bundle / "Contents/Info.plist").is_file())
        check("包结构：可执行", executable.is_file() and os.access(executable, os.X_OK))
        check("包结构：图标", icon.is_file() and icon.stat().st_size > 0)

        # 无站点图标的 Web App 也要有各自可区分的兜底图标（不能都显示 Desire 浏览器图标）。
        fallback_icons = []
        for extra_name, extra_slug in [("Alpha Local", "alpha"), ("Beta Local", "beta")]:
            extra_created = bridge("POST", "/webapps/add",
                                   {"url": f"http://localhost:9/{extra_slug}", "name": extra_name})
            extra_id = (extra_created.get("app") or {}).get("id")
            extra_installed = bridge("POST", "/webapps/launcher",
                                     {"id": extra_id, "action": "install"})
            fallback_icons.append(
                pathlib.Path(extra_installed.get("path") or "") / "Contents/Resources/AppIcon.icns")
        check("无站点图标启动器：各自生成不同兜底图标",
              all(p.is_file() and p.stat().st_size > 0 for p in fallback_icons)
              and len({p.read_bytes() for p in fallback_icons}) == len(fallback_icons),
              str(fallback_icons))
        lint = subprocess.run(["plutil", "-lint", str(bundle / "Contents/Info.plist")],
                              capture_output=True, text=True)
        check("Info.plist 合法", lint.returncode == 0, lint.stdout + lint.stderr)
        script = executable.read_text()
        check("脚本带应用 URL", f"desire://webapp/{app_id}" in script)
        check("脚本按完整路径寻址", "open -a " in script)
        check("脚本不碰安装版", "/Applications/Desire.app" not in script)

        # 已运行实例：执行启动器 → URL 唤起应用窗（窗口登记表在 /webapps 里报 open）。
        subprocess.run([str(executable)], check=False)
        wait_condition("应用窗打开", lambda: web_app_row(app_id).get("open") is True, timeout=25)
        check("启动器唤起应用窗", web_app_row(app_id).get("open") is True)

        # 移除启动器。
        removed = bridge("POST", "/webapps/launcher", {"id": app_id, "action": "remove"})
        check("移除启动器", removed.get("ok") is True and not bundle.exists(), str(removed))
        check("状态报未安装", web_app_row(app_id).get("launcherInstalled") is False)

        # 冷启动路径：重装启动器拿开发构建路径 → quit → open -a <app> <url> --args …
        again = bridge("POST", "/webapps/launcher", {"id": app_id, "action": "install"})
        app_path = ""
        match = re.search(r"APP='([^']+)'", executable.read_text())
        if match:
            app_path = match.group(1)
        check("冷启动前拿到开发构建路径", again.get("ok") is True and app_path.endswith(".app"), app_path)
        quit_app()
        launch = subprocess.run(
            ["open", "-a", app_path, f"desire://webapp/{app_id}",
             "--args", f"--data-dir={data_dir}", "--automation"],
            capture_output=True, text=True)
        check("冷启动命令成功", launch.returncode == 0, launch.stderr)
        wait_bridge(data_dir)
        wait_condition("冷启动后应用窗打开",
                       lambda: web_app_row(app_id).get("open") is True, timeout=25)
        check("冷启动后应用窗打开", web_app_row(app_id).get("open") is True)
        return 0
    finally:
        try:
            quit_app()
        except Exception:  # noqa: BLE001
            pass
        for _ in range(2):
            subprocess.run(["defaults", "delete", ISOLATED_PREFS],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if keep:
            print(f"kept data dir: {data_dir}")
        else:
            shutil.rmtree(data_dir, ignore_errors=True)
        failed = [name for name, ok in checks if not ok]
        print(f"\n网页应用启动器 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
        for name in failed:
            print(f"  ✗ {name}")
        if failed:
            sys.exit(1)


if __name__ == "__main__":
    sys.exit(main())
