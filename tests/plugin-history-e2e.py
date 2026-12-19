#!/usr/bin/env python3
"""扩展更新前快照 / 差异 / 确认回滚 E2E（v0.9.43 B-14）。

覆盖（封闭实例，全部本地 loopback/临时 .msex 文件，不联网）：
- 新装不捕获历史；v1 → v2 更新前捕获旧 Plugin + 资源树；
- /plugins/history 列表字段（不返回 js/css/资源原文）；
- /plugins/history/diff 版本/权限/主机/代码/资源计数；
- restore 缺 confirm、坏 entry、坏 id、未知 entry、未知插件；
- 恢复保留当前 id/isEnabled/pinned，恢复旧配置/资源/内容脚本并重过滤可选授权；
- 无资源（手写）插件的快照与恢复（resourcesPath 回到 nil，无资源目录）；
- 更新捕获失败（资源目录含 symlink / 超大数据文件）中止覆盖，旧插件/资源不变；
- clear 确认与清理；/plugins/remove 清理插件历史；
- pluginhistory 快照 PNG。

前置：封闭实例（bash tests/run-targeted.sh plugin-history 或 tools/launch-hermetic.sh）。
用法：python3 tests/plugin-history-e2e.py
"""

import json
import os
import pathlib
import shutil
import sys
import tempfile
import threading
import time
import urllib.parse
import urllib.request
import uuid
import zipfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, finish, ok, require_hermetic, snapshot_ok  # noqa: E402

PAGE_MATCHES = []
PAGE = """<!DOCTYPE html><html><head><meta charset="utf-8"><title>plugin history fixture</title></head>
<body><h1>Plugin History Fixture</h1><p>loopback page</p></body></html>"""


class Fixture(BaseHTTPRequestHandler):
    def do_GET(self):
        raw = PAGE.encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def log_message(self, *args):
        pass


def js(expr):
    return call("POST", "/execute", {"js": expr}).get("result")


def wait_for(expr, expected, timeout=12.0):
    deadline = time.time() + timeout
    value = ""
    while time.time() < deadline:
        try:
            value = js(expr) or ""
            if value == expected:
                return value
        except Exception:
            pass
        time.sleep(0.25)
    return value


def make_package(path, name, version, permissions, hosts, marker,
                 optional=None, options_page=None, war=None, files=None):
    manifest = {
        "manifest_version": 3,
        "name": name,
        "version": version,
        "description": f"{name} fixture",
        "author": "E2E",
        "permissions": permissions,
        "host_permissions": hosts,
        "content_scripts": [{
            "matches": list(PAGE_MATCHES or ["http://127.0.0.1/*"]),
            "js": ["probe.js"],
            "run_at": "document_start",
        }],
    }
    if optional:
        manifest["optional_permissions"] = optional
    if options_page:
        manifest["options_page"] = options_page
    if war:
        manifest["web_accessible_resources"] = war
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("manifest.json", json.dumps(manifest, ensure_ascii=False))
        zf.writestr(
            "probe.js",
            "document.documentElement.dataset.pluginHistory = "
            + json.dumps(marker) + ";\n")
        for rel, content in (files or {}).items():
            zf.writestr(rel, content)
    return path


def plugin_rows():
    return call("GET", "/plugins").get("plugins") or []


def row_named(name):
    return next((row for row in plugin_rows() if row.get("name") == name), None)


def row_for(plugin_id):
    return next((row for row in plugin_rows() if row.get("id") == plugin_id), None)


def history(plugin_id):
    return call("GET", "/plugins/history?id=" + urllib.parse.quote(plugin_id))


def history_diff(plugin_id, entry_id):
    query = ("?id=" + urllib.parse.quote(plugin_id)
             + "&entryID=" + urllib.parse.quote(entry_id))
    return call("GET", "/plugins/history/diff" + query)


def restore(plugin_id, entry_id, confirm=True):
    body = {"id": plugin_id, "entryID": entry_id}
    if confirm is not None:
        body["confirm"] = confirm
    return call("POST", "/plugins/history/restore", body)


def clear_history(plugin_id, confirm=True):
    body = {"id": plugin_id}
    if confirm is not None:
        body["confirm"] = confirm
    return call("POST", "/plugins/history/clear", body)


def marker_in_new_tab(url, expected, timeout=12.0):
    created = call("POST", "/new-tab", {"url": url})
    index = created.get("index")
    value = ""
    try:
        value = wait_for(
            "document.documentElement.dataset.pluginHistory || ''", expected, timeout)
    finally:
        if index is not None:
            try:
                call("POST", "/close-tab", {"index": index})
            except Exception:
                pass
    return value


def main() -> int:
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    ok("封闭实例数据目录可用", bool(data_dir))

    server = None
    plugin_ids = []
    work = pathlib.Path(tempfile.mkdtemp(prefix="plugin-history-e2e-"))
    try:
        server = ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        port = server.server_address[1]
        page_base = f"http://127.0.0.1:{port}"
        PAGE_MATCHES[:] = [f"http://127.0.0.1:{port}/*"]

        # v1 包：基础权限/主机/可选权限/options/WAR + 资源文件
        pkg1 = make_package(
            work / "fixture-v1.msex", "Plugin History Fixture", "1.0.0",
            ["storage"], ["http://127.0.0.1/*"], "version-one",
            optional=["notifications"], options_page="options.html",
            war=["data/old.txt"],
            files={
                "data/old.txt": "old-v1",
                "data/keep.txt": "keep-v1",
                "options.html": "<html><body>v1 options</body></html>",
            })
        installed = call("POST", "/plugins/install-msex",
                         {"path": str(pkg1), "trust": True, "source": "local"})
        ok("v1 安装成功", installed.get("ok") is True
           and installed.get("version") == "1.0.0", installed)
        plugin_id = installed.get("id")
        if plugin_id:
            plugin_ids.append(plugin_id)

        row = row_named("Plugin History Fixture")
        ok("v1 插件摘要正确",
           row is not None and row.get("version") == "1.0.0"
           and row.get("permissions") == ["storage"]
           and row.get("hostPermissions") == ["http://127.0.0.1/*"]
           and row.get("optionalPermissions") == ["notifications"]
           and row.get("hasOptionsPage") is True
           and row.get("webAccessibleResources") == 1
           and row.get("contentScriptBlocks") == 1, row)

        marker_v1 = marker_in_new_tab(
            f"{page_base}/page?t={time.time()}", "version-one")
        ok("v1 内容脚本从资源目录执行", marker_v1 == "version-one", marker_v1)

        h0 = history(plugin_id or "")
        ok("新装不捕获历史", h0.get("ok") is True
           and len(h0.get("entries") or []) == 0, h0)
        bad_id = call("GET", "/plugins/history?id=not-a-uuid")
        ok("无效插件 id 拒绝",
           bad_id.get("ok") is False
           and bad_id.get("code") in ("invalid-id", "invalid-input"), bad_id)

        # v2 包：版本/权限/主机/可选权限/options/JS/资源文件变化
        pkg2 = make_package(
            work / "fixture-v2.msex", "Plugin History Fixture", "2.0.0",
            ["storage", "tabs"], ["http://127.0.0.1/*", "https://example.com/*"],
            "version-two-updated-longer",
            optional=["notifications", "alarms"], war=["data/new.txt", "data/new2.txt"],
            files={
                "data/new.txt": "new-v2",
                "data/new2.txt": "new2-v2",
                "data/keep.txt": "keep-version-2-changed",
            })
        updated = call("POST", "/plugins/install-msex",
                       {"path": str(pkg2), "trust": True, "source": "local"})
        ok("v2 更新成功", updated.get("ok") is True
           and updated.get("version") == "2.0.0", updated)
        row2 = row_for(plugin_id or "")
        ok("v2 插件摘要更新",
           row2 is not None
           and row2.get("version") == "2.0.0"
           and row2.get("permissions") == ["storage", "tabs"]
           and "https://example.com/*" in (row2.get("hostPermissions") or [])
           and row2.get("hasOptionsPage") is False
           and row2.get("webAccessibleResources") == 2, row2)

        h1 = history(plugin_id or "")
        entries = h1.get("entries") or []
        ok("更新前捕获旧版本快照", h1.get("ok") is True and len(entries) >= 1, h1)
        v1_entry = next((e for e in entries
                         if e.get("version") == "1.0.0" and e.get("valid")), None)
        ok("v1 条目元数据完整",
           v1_entry is not None
           and v1_entry.get("reason") == "update"
           and v1_entry.get("resourceFileCount", 0) > 0
           and v1_entry.get("resourcesBytes", 0) > 0
           and bool(v1_entry.get("capturedAtISO"))
           and "jsCode" not in v1_entry
           and "resourcesPath" not in v1_entry, v1_entry)

        marker_v2 = marker_in_new_tab(
            f"{page_base}/page?t={time.time()}&v=2", "version-two-updated-longer")
        ok("v2 内容脚本使用新资源", marker_v2 == "version-two-updated-longer", marker_v2)

        diff_res = history_diff(plugin_id or "", (v1_entry or {}).get("id", ""))
        diff = diff_res.get("diff") or {}
        ok("diff 成功", diff_res.get("ok") is True
           and diff_res.get("entryID") == (v1_entry or {}).get("id"), diff_res)
        ok("diff 字段/权限/主机/可选权限",
           "version" in (diff.get("changedFields") or [])
           and "permissions" in (diff.get("changedFields") or [])
           and "hostPermissions" in (diff.get("changedFields") or [])
           and diff.get("addedPermissions") == ["tabs"]
           and diff.get("removedPermissions") == []
           and "https://example.com/*" in (diff.get("addedHostPermissions") or [])
           and diff.get("addedOptionalPermissions") == ["alarms"], diff)
        ok("diff 代码与资源变化计数",
           diff.get("codeChanged") is True
           and diff.get("resourcesChanged") is True
           and diff.get("resourceFilesAdded", 0) >= 1
           and diff.get("resourceFilesRemoved", 0) >= 1
           and diff.get("resourceFilesChanged", 0) >= 1
           and diff.get("resourceBytesDelta") != 0, diff)

        # 坏条目：非法 JSON meta 标 invalid；diff/restore 返回 invalid-history
        history_root = pathlib.Path(data_dir) / "plugin-history" / (plugin_id or "")
        bad_entry_id = "history-20260101-000000-deadbeef"
        bad_entry_dir = history_root / bad_entry_id
        bad_entry_dir.mkdir(parents=True, exist_ok=True)
        (bad_entry_dir / "meta.json").write_text("{not-json", encoding="utf-8")
        bad_entry_dir.joinpath("plugin.json").write_text("{}", encoding="utf-8")
        h_bad = history(plugin_id or "")
        bad_row = next((e for e in (h_bad.get("entries") or [])
                        if e.get("id") == bad_entry_id), None)
        ok("损坏条目在列表标 invalid",
           bad_row is not None and bad_row.get("valid") is False
           and bad_row.get("errorCode") == "invalid-history", bad_row)
        bad_diff = history_diff(plugin_id or "", bad_entry_id)
        ok("损坏条目 diff 返回 invalid-history",
           bad_diff.get("ok") is False
           and bad_diff.get("code") == "invalid-history", bad_diff)
        bad_restore = restore(plugin_id or "", bad_entry_id, True)
        ok("损坏条目恢复返回 invalid-history",
           bad_restore.get("ok") is False
           and bad_restore.get("code") == "invalid-history", bad_restore)

        # 缺 confirm / 未知 entry / 未知插件
        no_confirm = restore(plugin_id or "", (v1_entry or {}).get("id", ""), None)
        ok("恢复缺 confirm 拒绝",
           no_confirm.get("ok") is False
           and no_confirm.get("code") == "confirm-required", no_confirm)
        missing_entry = restore(plugin_id or "", "history-20260101-000000-00000000", True)
        ok("恢复未知 entry 返回 history-not-found",
           missing_entry.get("ok") is False
           and missing_entry.get("code") == "history-not-found", missing_entry)
        unknown_plugin = restore(str(uuid.uuid4()), (v1_entry or {}).get("id", ""), True)
        ok("恢复未知插件返回 plugin-not-found",
           unknown_plugin.get("ok") is False
           and unknown_plugin.get("code") == "plugin-not-found", unknown_plugin)
        bad_restore_id = restore(plugin_id or "", "bad-id", True)
        ok("恢复非法 entryID 拒绝",
           bad_restore_id.get("ok") is False
           and bad_restore_id.get("code") in ("invalid-id", "invalid-input"),
           bad_restore_id)

        # 可选授权：v2 授予 alarms；恢复 v1 后应被重过滤掉
        grant = call("POST", "/extensions/optional-permissions", {
            "id": plugin_id, "action": "grant", "permission": "alarms"})
        ok("v2 授予 alarms 成功", grant.get("ok") is True
           and "alarms" in (grant.get("granted") or []), grant)

        # 改启用/固定状态，验证恢复保留
        call("POST", "/plugins/pin", {"id": plugin_id, "pinned": True})
        call("POST", "/plugins/setEnabled", {"id": plugin_id, "enabled": False})
        before = row_for(plugin_id or "")
        ok("恢复前插件已停用并固定",
           before is not None and before.get("pinned") is True
           and before.get("enabled") is False, before)

        restored = restore(plugin_id or "", (v1_entry or {}).get("id", ""), True)
        ok("恢复成功并返回 receipt",
           restored.get("ok") is True
           and restored.get("pluginID") == plugin_id
           and restored.get("entryID") == (v1_entry or {}).get("id")
           and restored.get("restoredVersion") == "1.0.0"
           and restored.get("resourceFileCount") == (v1_entry or {}).get("resourceFileCount")
           and restored.get("resourcesBytes") == (v1_entry or {}).get("resourcesBytes"),
           restored)

        after = row_for(plugin_id or "")
        ok("恢复保留当前启用状态/固定/id",
           after is not None and after.get("id") == plugin_id
           and after.get("enabled") is False
           and after.get("pinned") is True, after)
        ok("恢复旧版本配置/权限/主机/options",
           after is not None
           and after.get("version") == "1.0.0"
           and after.get("permissions") == ["storage"]
           and after.get("hostPermissions") == ["http://127.0.0.1/*"]
           and after.get("optionalPermissions") == ["notifications"]
           and after.get("optionalGrantedPermissions") == []
           and after.get("hasOptionsPage") is True
           and after.get("optionsPage") == "options.html"
           and after.get("webAccessibleResources") == 1
           and after.get("contentScriptBlocks") == 1, after)

        h2 = history(plugin_id or "")
        entries2 = h2.get("entries") or []
        reasons = [e.get("reason") for e in entries2]
        ok("恢复后历史包含 before-restore 与 restore",
           "before-restore" in reasons and "restore" in reasons
           and len([e for e in entries2 if e.get("valid")]) >= 2, entries2)

        orig_after = history_diff(plugin_id or "", (v1_entry or {}).get("id", ""))
        orig_diff = orig_after.get("diff") or {}
        ok("恢复后当前态与原 v1 快照无差异",
           orig_after.get("ok") is True
           and orig_diff.get("changedFields") == []
           and orig_diff.get("resourcesChanged") is False, orig_after)

        # 启用后新标签页验证旧内容脚本/资源已恢复
        call("POST", "/plugins/setEnabled", {"id": plugin_id, "enabled": True})
        marker_restored = marker_in_new_tab(
            f"{page_base}/page?t={time.time()}&v=1r", "version-one")
        ok("恢复后内容脚本/资源为 v1",
           marker_restored == "version-one", marker_restored)
        options_opened = call("POST", "/plugins/options", {"id": plugin_id})
        ok("恢复后 options 页可打开",
           options_opened.get("ok") is True, options_opened)

        # clear 确认/清理
        no_confirm_clear = clear_history(plugin_id or "", None)
        ok("清空历史缺 confirm 拒绝",
           no_confirm_clear.get("ok") is False
           and no_confirm_clear.get("code") == "confirm-required", no_confirm_clear)
        cleared = clear_history(plugin_id or "", True)
        ok("清空历史成功并计数",
           cleared.get("ok") is True and cleared.get("removed", 0) >= 3, cleared)
        h_clear = history(plugin_id or "")
        ok("清空后历史为空", h_clear.get("ok") is True
           and len(h_clear.get("entries") or []) == 0, h_clear)
        after_clear_row = row_for(plugin_id or "")
        ok("清空历史不影响插件",
           after_clear_row is not None
           and after_clear_row.get("version") == "1.0.0"
           and after_clear_row.get("enabled") is True, after_clear_row)

        # 无资源（手写）插件：更新捕获无资源快照，恢复回到无资源
        nores_name = "Plugin History NoRes"
        added = call("POST", "/plugins/add", {
            "name": nores_name, "js": "globalThis.__pluginHistoryNoRes = 1;",
            "patterns": ["*"]})
        nores_id = added.get("id")
        ok("无资源插件创建成功", added.get("ok") is True and bool(nores_id), added)
        if nores_id:
            plugin_ids.append(nores_id)
        pkg_nores = make_package(
            work / "nores-v2.msex", nores_name, "2.0.0",
            ["storage"], ["http://127.0.0.1/*"], "nores-v2",
            files={"data/nores.txt": "nores"})
        nores_update = call("POST", "/plugins/install-msex",
                            {"path": str(pkg_nores), "trust": True, "source": "local"})
        ok("无资源插件更新成功", nores_update.get("ok") is True
           and nores_update.get("version") == "2.0.0", nores_update)
        h_nores = history(nores_id or "")
        nores_entry = next((e for e in (h_nores.get("entries") or [])
                            if e.get("version") == "1.0" and e.get("valid")), None)
        ok("无资源旧快照记录 0 资源",
           nores_entry is not None
           and nores_entry.get("resourceFileCount") == 0
           and nores_entry.get("resourcesBytes") == 0, h_nores)
        nores_restore = restore(nores_id or "", (nores_entry or {}).get("id", ""), True)
        ok("无资源插件恢复成功",
           nores_restore.get("ok") is True
           and nores_restore.get("restoredVersion") == "1.0"
           and nores_restore.get("resourceFileCount") == 0, nores_restore)
        nores_row = row_for(nores_id or "")
        ok("无资源插件恢复后无资源块",
           nores_row is not None and nores_row.get("version") == "1.0"
           and nores_row.get("contentScriptBlocks") == 0
           and nores_row.get("hasOptionsPage") is False, nores_row)
        nores_res_dir = pathlib.Path(data_dir) / "PluginResources" / (nores_id or "")
        ok("无资源插件恢复后资源目录不存在", not nores_res_dir.exists(), str(nores_res_dir))

        # 卸载插件清历史
        removed = call("POST", "/plugins/remove", {"id": nores_id})
        ok("卸载无资源插件成功", removed.get("ok") is True, removed)
        gone_history = history(nores_id or "")
        ok("卸载后历史随插件清除",
           gone_history.get("ok") is False
           and gone_history.get("code") == "plugin-not-found"
           and not (pathlib.Path(data_dir) / "plugin-history" / (nores_id or "")).exists(),
           gone_history)

        # 更新捕获失败（symlink）：中止覆盖，旧插件/资源不变
        resources_dir = pathlib.Path(data_dir) / "PluginResources" / (plugin_id or "")
        ok("主插件资源目录存在", resources_dir.is_dir(), str(resources_dir))
        pkg3 = make_package(
            work / "fixture-v3.msex", "Plugin History Fixture", "3.0.0",
            ["storage"], ["http://127.0.0.1/*"], "version-three",
            files={"data/third.txt": "third"})
        link = resources_dir / "evil-link"
        try:
            os.symlink("/etc/hosts", link)
            failed_link = call("POST", "/plugins/install-msex",
                               {"path": str(pkg3), "trust": True, "source": "local"})
            ok("捕获失败（symlink）中止更新",
               "history-write-failed" in (failed_link.get("error") or ""), failed_link)
            row_after_fail = row_for(plugin_id or "")
            ok("捕获失败后旧插件版本不变",
               row_after_fail is not None
               and row_after_fail.get("version") == "1.0.0", row_after_fail)
        finally:
            try:
                link.unlink()
            except OSError:
                pass

        # 更新捕获失败（超大资源）：sparse file > 50MB，零覆盖
        big = resources_dir / "too-big.bin"
        try:
            with open(big, "wb") as handle:
                handle.truncate(50 * 1024 * 1024 + 1024)
            failed_big = call("POST", "/plugins/install-msex",
                              {"path": str(pkg3), "trust": True, "source": "local"})
            ok("捕获失败（超大资源）中止更新",
               "history-write-failed" in (failed_big.get("error") or ""), failed_big)
            row_after_big = row_for(plugin_id or "")
            ok("超大资源失败后旧插件版本不变",
               row_after_big is not None
               and row_after_big.get("version") == "1.0.0", row_after_big)
        finally:
            try:
                big.unlink()
            except OSError:
                pass

        h_after_fail = history(plugin_id or "")
        ok("捕获失败不产生半截历史",
           h_after_fail.get("ok") is True
           and len(h_after_fail.get("entries") or []) == 0, h_after_fail)
        tmp_leftovers = [p for p in history_root.iterdir()
                         if p.name.startswith(".tmp-")] if history_root.is_dir() else []
        ok("捕获失败不遗留临时目录", not tmp_leftovers, tmp_leftovers)
        marker_after_fail = marker_in_new_tab(
            f"{page_base}/page?t={time.time()}&v=1f", "version-one")
        ok("捕获失败后旧资源仍可用", marker_after_fail == "version-one", marker_after_fail)

        # pluginhistory 固定夹具快照
        snap_res, snap_ok = snapshot_ok("pluginhistory")
        ok("pluginhistory 快照产出 PNG",
           snap_ok and snap_res.get("width", 0) > 100
           and snap_res.get("height", 0) > 100, snap_res)
    finally:
        for ident in plugin_ids:
            try:
                call("POST", "/plugins/remove", {"id": ident})
            except Exception:
                pass
            # 兜底：仅清理本次脚本创建 id 对应的目录（不动其它数据）。
            try:
                shutil.rmtree(pathlib.Path(data_dir) / "plugin-history" / ident,
                              ignore_errors=True)
            except Exception:
                pass
            try:
                shutil.rmtree(pathlib.Path(data_dir) / "PluginResources" / ident,
                              ignore_errors=True)
            except Exception:
                pass
        if server is not None:
            try:
                server.shutdown()
                server.server_close()
            except Exception:
                pass
        shutil.rmtree(work, ignore_errors=True)

    return finish()


if __name__ == "__main__":
    sys.exit(main())
