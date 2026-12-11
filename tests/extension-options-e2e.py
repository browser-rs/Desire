#!/usr/bin/env python3
"""扩展 options/WAR/content-script 生命周期 E2E（v0.9.16 ①-1/①-2）。

覆盖：
  1) 安装带 options_page + web_accessible_resources + content_scripts 的 .msex；
  2) /plugins 回显 hasOptionsPage/optionsPage/WAR 数量/内容脚本块数；
  3) /plugins/options 能打开配置页窗口；
  4) 新标签页里 document_start 内容脚本先于页面脚本执行；
  5) WAR 图片可加载、非 WAR 文件被拒绝。

用法：python3 tests/extension-options-e2e.py
"""
import json
import pathlib
import plistlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
PAGE_PORT = 18880
PNG = bytes.fromhex(
    "89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c489"
    "0000000d49444154789c6360000000020001e221bc330000000049454e44ae426082")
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
    pkg = folder / "pkg"
    (pkg / "icons").mkdir(parents=True)
    (pkg / "icons" / "icon.png").write_bytes(PNG)
    (pkg / "secret.txt").write_text("not web accessible", encoding="utf-8")
    (pkg / "options.html").write_text(
        "<html><body><h1 id='opt'>Options loaded</h1>"
        "<script>document.title = chrome.runtime.getURL('icons/icon.png');</script>"
        "</body></html>", encoding="utf-8")
    (pkg / "content.js").write_text(
        "document.documentElement.dataset.desireStart = '1';\n"
        "var good = new Image();\n"
        "good.onload = function(){ document.documentElement.dataset.desireWar = '1'; };\n"
        "good.onerror = function(){ document.documentElement.dataset.desireWar = '0'; };\n"
        "good.src = chrome.runtime.getURL('icons/icon.png');\n"
        "var bad = new Image();\n"
        "bad.onload = function(){ document.documentElement.dataset.desirePrivate = 'leak'; };\n"
        "bad.onerror = function(){ document.documentElement.dataset.desirePrivate = 'blocked'; };\n"
        "bad.src = chrome.runtime.getURL('secret.txt');\n",
        encoding="utf-8")
    manifest = {
        "manifest_version": 3,
        "name": "Options Fixture",
        "version": "1.0",
        "options_page": "options.html",
        "web_accessible_resources": ["icons/icon.png"],
        "content_scripts": [{
            "matches": [f"http://127.0.0.1:{PAGE_PORT}/*"],
            "js": ["content.js"],
            "run_at": "document_start",
            "all_frames": False,
        }],
    }
    (pkg / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
    out = folder / "options-fixture.msex"
    subprocess.run(["/usr/bin/zip", "-q", "-r", str(out), "."],
                   cwd=pkg, check=True)
    return out


def make_safari_package(folder):
    pkg = folder / "SafariFixture.safariextension"
    pkg.mkdir()
    (pkg / "safari.js").write_text(
        "document.documentElement.dataset.safariStart = '1';\n",
        encoding="utf-8")
    (pkg / "popup.html").write_text(
        "<html><body><h1>Safari popup</h1></body></html>", encoding="utf-8")
    info = {
        "CFBundleName": "Safari Fixture",
        "CFBundleIdentifier": "test.safari.fixture",
        "CFBundleShortVersionString": "2.1",
        "Description": "Legacy Safari package",
        "Content": {
            "Scripts": [{
                "Path": "safari.js",
                "Whitelist": [f"http://127.0.0.1:{PAGE_PORT}/*"],
                "RunAt": "document_start",
            }],
        },
        "Toolbar": {"Items": [{"Popover": "popup.html"}]},
    }
    (pkg / "Info.plist").write_bytes(plistlib.dumps(info))
    return pkg


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-ext-options-"))
    page_dir = folder / "site"
    page_dir.mkdir()
    (page_dir / "index.html").write_text(
        "<html><body><p id='probe'>start=unknown</p>"
        "<script>document.getElementById('probe').textContent = "
        "'start=' + (document.documentElement.dataset.desireStart || '0');</script>"
        "</body></html>", encoding="utf-8")
    server = subprocess.Popen(
        [sys.executable, "-m", "http.server", str(PAGE_PORT),
         "--directory", str(page_dir)],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    plugin_ids = []
    try:
        package = make_package(folder)
        installed = call("POST", "/plugins/install-msex",
                         {"path": str(package), "trust": True})
        ok("安装 options/WAR 扩展", installed.get("ok") is not False, installed)
        safari = make_safari_package(folder)
        safari_installed = call("POST", "/plugins/install-msex",
                                {"path": str(safari), "trust": True})
        ok("安装 Safari 旧包", safari_installed.get("ok") is not False,
           safari_installed)
        listed = call("GET", "/plugins").get("plugins", [])
        row = next((p for p in listed if p.get("name") == "Options Fixture"), None)
        ok("插件列表出现", row is not None, listed)
        if row:
            plugin_ids.append(row.get("id"))
            ok("回显 options 页", row.get("hasOptionsPage") is True
               and row.get("optionsPage") == "options.html", row)
            ok("回显 WAR 数量", row.get("webAccessibleResources") == 1, row)
            ok("回显内容脚本块", row.get("contentScriptBlocks") == 1, row)
            opened = call("POST", "/plugins/options", {"id": row.get("id")})
            ok("打开 options 页", opened.get("ok") is True, opened)
        safari_row = next((p for p in listed if p.get("name") == "Safari Fixture"),
                          None)
        ok("Safari 旧包进入列表", safari_row is not None, listed)
        if safari_row:
            plugin_ids.append(safari_row.get("id"))
            ok("Safari 旧包内容脚本块",
               safari_row.get("contentScriptBlocks") == 1, safari_row)

        call("POST", "/new-tab",
             {"url": f"http://127.0.0.1:{PAGE_PORT}/index.html"})
        time.sleep(1.5)
        probe = call("POST", "/execute", {
            "js": "JSON.stringify({start:document.documentElement.dataset.desireStart||'',"
                  "war:document.documentElement.dataset.desireWar||'',"
                  "private:document.documentElement.dataset.desirePrivate||'',"
                  "safari:document.documentElement.dataset.safariStart||'',"
                  "text:document.getElementById('probe').textContent})"
        })
        value = probe.get("result") or probe.get("value") or ""
        ok("document_start 先于页面脚本", '"start":"1"' in value and 'start=1' in value, probe)
        ok("WAR 图片可加载", '"war":"1"' in value, probe)
        ok("非 WAR 文件被拒绝", '"private":"blocked"' in value, probe)
        ok("Safari 旧包脚本执行", '"safari":"1"' in value, probe)
    finally:
        for plugin_id in plugin_ids:
            try:
                call("POST", "/plugins/remove", {"id": plugin_id})
            except Exception:
                pass
        server.terminate()
        try:
            server.wait(timeout=2)
        except Exception:
            pass
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nExtension options E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
