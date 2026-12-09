#!/usr/bin/env python3
"""扩展权限/校验和/内置目录 E2E（v0.9.7 件 ①-2）。

覆盖：
- 随包目录（catalog.json）可列出、可一键装，装出来的插件带 packageHash/
  sourceKind=bundled/权限与风险；
- 随包示例扩展真的注入页面（word-count 徽标）；
- 本地 .msex 的权限清单（unsupported 标记、风险档）；
- 校验和不匹配拒绝安装；
- 包内容变化、未签名、用户未确认 → 拒绝更新；确认后更新成功；
- 用户目录 `<data-dir>/Plugins/catalog.json` 覆盖随包目录（file:// 条目）。

前置：封闭实例（run-targeted --fresh）。
用法：python3 tests/plugin-permissions-e2e.py
（或 bash tests/run-targeted.sh plugin-permissions）
"""

import hashlib
import json
import pathlib
import sys
import threading
import time
import urllib.request
import uuid
import zipfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []
created_plugin_ids = []

PAGE = """<!DOCTYPE html><html><head><meta charset="utf-8"><title>fixture</title></head>
<body><h1>Fixture page</h1><p>one two three four five six seven eight nine ten</p></body></html>"""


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


def js(expr):
    return call("POST", "/execute", {"js": expr}).get("result")


def wait_for(expr, timeout=12.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            value = js(expr)
            if value:
                return value
        except Exception:
            pass
        time.sleep(0.25)
    return None


class Fixture(BaseHTTPRequestHandler):
    def do_GET(self):
        raw = PAGE.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def log_message(self, *args):
        pass


def make_package(path, name, version, permissions, hosts, marker):
    manifest = {
        "manifest_version": 3,
        "name": name,
        "version": version,
        "description": f"{name} fixture",
        "author": "E2E",
        "permissions": permissions,
        "host_permissions": hosts,
        "content_scripts": [{
            "matches": ["http://*/*", "https://*/*"],
            "js": ["probe.js"],
            "run_at": "document_idle",
        }],
    }
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("manifest.json", json.dumps(manifest, ensure_ascii=False))
        zf.writestr("probe.js", f"window.__probe = {json.dumps(marker)};\n")
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def install_file(path, expected_hash=None, trust=True, source="local"):
    body = {"path": str(path), "trust": trust, "source": source}
    if expected_hash:
        body["sha256"] = expected_hash
    return call("POST", "/plugins/install-msex", body)


def plugin_rows():
    return call("GET", "/plugins").get("plugins") or []


def row_named(name):
    return next((row for row in plugin_rows() if row.get("name") == name), None)


def main() -> int:
    guard_single_dev_instance()
    data_dir = instance_data_dir()
    if not data_dir:
        print("✗ 需要封闭实例（--data-dir）")
        return 2

    fixture = ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
    threading.Thread(target=fixture.serve_forever, daemon=True).start()
    fixture_port = fixture.server_address[1]
    work = pathlib.Path(f"/tmp/plugin-e2e-{int(time.time())}")
    work.mkdir(parents=True, exist_ok=True)
    try:
        # 1) 随包目录
        catalog = call("GET", "/plugins/catalog")
        entries = catalog.get("entries") or []
        entry = next((e for e in entries if e.get("name") == "Page Word Count"), None)
        ok("随包目录可用", catalog.get("source") == "bundled" and bool(entry), catalog)
        ok("目录条目带校验和与权限",
           bool(entry) and len(entry.get("sha256") or "") == 64
           and entry.get("installable") is True
           and entry.get("riskLevel") == "high", entry)

        installed = call("POST", "/plugins/catalog/install", {"name": "Page Word Count"})
        ok("目录一键安装成功", installed.get("ok") is True, installed)
        if installed.get("ok"):
            created_plugin_ids.append(installed.get("id"))
        ok("目录安装带来源与哈希",
           installed.get("sourceKind") == "bundled"
           and installed.get("packageHash") == (entry or {}).get("sha256")
           and installed.get("signatureVerified") is False, installed)

        # 2) 随包示例扩展真的注入页面
        call("POST", "/navigate", {"url": f"http://127.0.0.1:{fixture_port}/demo"})
        badge = wait_for("document.getElementById('desire-word-count-badge')?.textContent || ''")
        ok("随包扩展注入页面（word count）", bool(badge) and "words" in str(badge), badge)

        # 3) 本地包权限清单
        perm_pkg = work / "perm-probe.msex"
        perm_hash = make_package(
            perm_pkg, "Perm Probe", "1.0",
            ["tabs", "cookies", "nativeMessaging", "noSuchPermission"],
            ["<all_urls>"], "perm-v1")
        perm = install_file(perm_pkg, perm_hash)
        ok("本地包安装成功", perm.get("ok") is True, perm)
        if perm.get("ok"):
            created_plugin_ids.append(perm.get("id"))
        ok("权限清单完整",
           perm.get("permissions") == ["tabs", "cookies", "nativeMessaging", "noSuchPermission"]
           and perm.get("hostPermissions") == ["<all_urls>"], perm)
        ok("不支持的权限被标出",
           set(perm.get("unsupportedPermissions") or []) == {"nativeMessaging", "noSuchPermission"},
           perm)
        ok("全站权限 → 高风险", perm.get("riskLevel") == "high", perm)
        ok("本地包标记未签名",
           perm.get("sourceKind") == "local" and perm.get("signatureVerified") is False, perm)

        # 4) 校验和不匹配拒绝
        bad_hash = "0" * 64
        mismatch = install_file(perm_pkg, bad_hash)
        ok("校验和不匹配拒绝安装", "checksum mismatch" in (mismatch.get("error") or "").lower(),
           mismatch)

        # 5) 内容变化 + 未确认 → 拒绝更新
        v2 = work / "perm-probe-v2.msex"
        v2_hash = make_package(
            v2, "Perm Probe", "1.1",
            ["tabs", "cookies", "downloads"],
            ["<all_urls>", "https://example.com/*"], "perm-v2")
        refused = install_file(v2, v2_hash, trust=False)
        ok("未签名更新未确认 → 拒绝",
           "changes the package contents" in (refused.get("error") or "").lower(), refused)
        updated = install_file(v2, v2_hash, trust=True)
        ok("确认后更新成功",
           updated.get("ok") is True and updated.get("version") == "1.1", updated)
        ok("更新后权限扩大可见",
           "downloads" in (updated.get("permissions") or [])
           and "https://example.com/*" in (updated.get("hostPermissions") or []), updated)

        # 6) 用户目录覆盖随包目录（file:// 条目）
        user_catalog_dir = pathlib.Path(data_dir) / "Plugins"
        user_catalog_dir.mkdir(parents=True, exist_ok=True)
        local_pkg = work / "catalog-local.msex"
        local_hash = make_package(
            local_pkg, "Catalog Local", "1.0", ["storage"], ["https://local.example/*"], "local-v1")
        (user_catalog_dir / "catalog.json").write_text(json.dumps({
            "version": 1,
            "entries": [{
                "name": "Catalog Local",
                "version": "1.0",
                "author": "E2E",
                "description": "Local catalog entry",
                "downloadURL": f"file://{local_pkg}",
                "sha256": local_hash,
                "permissions": ["storage"],
                "hostPermissions": ["https://local.example/*"],
            }],
        }))
        local_catalog = call("GET", "/plugins/catalog")
        ok("用户目录覆盖随包目录",
           local_catalog.get("source") == "local"
           and any(e.get("name") == "Catalog Local" for e in local_catalog.get("entries") or []),
           local_catalog)
        local_install = call("POST", "/plugins/catalog/install", {"name": "Catalog Local"})
        ok("本地目录 file:// 条目可装",
           local_install.get("ok") is True and local_install.get("sourceKind") == "local",
           local_install)
        if local_install.get("ok"):
            created_plugin_ids.append(local_install.get("id"))
    finally:
        fixture.shutdown()
        fixture.server_close()
        try:
            (pathlib.Path(data_dir) / "Plugins" / "catalog.json").unlink(missing_ok=True)
        except Exception:
            pass
        for plugin_id in created_plugin_ids:
            try:
                call("POST", "/plugins/remove", {"id": plugin_id})
            except Exception:
                pass
        import shutil
        shutil.rmtree(work, ignore_errors=True)

    failed = [name for name, good in checks if not good]
    print(f"\n扩展权限 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
