#!/usr/bin/env python3
"""扩展可选权限授予/撤销 E2E（v0.9.37 B-08）。

覆盖：安装含 optional_permissions 的新包 → 运行时 optional-not-granted；
显式 grant 后同一 background context RPC 放行；revoke 后再次拒绝；
未声明/不支持/非法 host 原子拒绝；legacy 包兼容；插件摘要与快照。
用法：python3 tests/extension-optional-permissions-e2e.py（run-targeted extension-optional-permissions）
前置：封闭实例。不占前台、不联网、不碰正式版。
"""
import json
import os
import pathlib
import shutil
import sys
import tempfile
import time
import urllib.error
import urllib.request
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"), flush=True)


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def make_package(folder, name, permissions, optional):
    manifest = {
        "manifest_version": 3,
        "name": name,
        "version": "1.0",
        "background": {"service_worker": "bg.js"},
        "permissions": permissions,
        "optional_permissions": optional,
    }
    bg = "window.__optLoaded = true;"
    out = folder / (name.replace(" ", "_") + ".msex")
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("manifest.json", json.dumps(manifest))
        z.writestr("bg.js", bg)
    return out


def wait_plugin(name, timeout=8):
    deadline = time.time() + timeout
    while time.time() < deadline:
        plugins = call("GET", "/plugins").get("plugins") or []
        hit = next((p for p in plugins if p.get("name") == name), None)
        if hit:
            return hit
        time.sleep(.25)
    return None


def storage_probe(plugin_id, timeout=6):
    deadline = time.time() + timeout
    call("POST", "/plugins/bg-eval", {
        "id": plugin_id, "js": "window.__optResult = null; 'cleared'"})
    start_js = ("chrome.storage.local.get(null, function(result){"
                " window.__optResult = { ok: !chrome.runtime.lastError,"
                " error: chrome.runtime.lastError ? chrome.runtime.lastError.message : null,"
                " hasStorage: typeof chrome.storage !== 'undefined' }; }); 'started'")
    while time.time() < deadline:
        raw = call("POST", "/plugins/bg-eval", {
            "id": plugin_id, "js": "JSON.stringify(window.__optResult || null)"}).get("result")
        try:
            parsed = json.loads(raw) if isinstance(raw, str) and raw else None
        except Exception:
            parsed = None
        if parsed is not None:
            return parsed
        # 新装插件刚出现在 /plugins 时 background webview 可能还在加载；
        # 初始探针若落在空页上会被丢弃，这里在每次轮询重新起一次。
        call("POST", "/plugins/bg-eval", {"id": plugin_id, "js": start_js})
        time.sleep(.2)
    return None


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-b08-optional-"))
    tag = f"opt-{int(time.time())}"
    plugin_ids = []
    try:
        name = f"Optional Permissions {tag}"
        pkg = make_package(folder, name, permissions=["tabs"],
                           optional=["storage", "alarms", "history"])
        installed = call("POST", "/plugins/install-msex", {"path": str(pkg), "trust": True})
        ok("安装含 optional_permissions 的新包", installed.get("ok") is not False, installed)
        hit = wait_plugin(name)
        if hit:
            plugin_ids.append(hit["id"])
            ok("插件摘要：未授予 optional 列出且无 legacy",
               hit.get("legacyMode") is False
               and hit.get("optionalGrantedPermissions") == []
               and set(hit.get("optionalUngrantedPermissions") or []) >= {"storage", "alarms", "history"},
               hit)
            ok("GET /plugins 列出可选未授予项",
               set(hit.get("optionalUngrantedPermissions") or [])
               >= {"storage", "alarms", "history"}, hit)
            probe0 = storage_probe(hit["id"])
            ok("未授予时 background storage RPC 被拒绝 permission-optional-not-granted",
               probe0 and probe0.get("ok") is False
               and "permission-optional-not-granted" in (probe0.get("error") or ""), probe0)

            granted = call("POST", "/extensions/optional-permissions", {
                "id": hit["id"], "action": "grant", "permission": "storage"})
            ok("显式 grant storage：返回 granted/changed",
               granted.get("ok") is True and granted.get("changed") is True
               and granted.get("granted") == ["storage"]
               and "storage" in (granted.get("effective") or [])
               and "storage" not in (granted.get("ungranted") or []), granted)
            probe1 = storage_probe(hit["id"])
            ok("授予后同一 background context RPC 放行",
               probe1 and probe1.get("ok") is True and probe1.get("hasStorage") is True, probe1)
            updated = wait_plugin(name)
            ok("GET /plugins 回显已授予",
               updated and updated.get("optionalGrantedPermissions") == ["storage"], updated)

            revoked = call("POST", "/extensions/optional-permissions", {
                "id": hit["id"], "action": "revoke", "permission": "storage"})
            ok("显式 revoke：返回 granted=[]/changed",
               revoked.get("ok") is True and revoked.get("granted") == []
               and revoked.get("changed") is True, revoked)
            probe2 = storage_probe(hit["id"])
            ok("撤销后 RPC 立即再次拒绝",
               probe2 and probe2.get("ok") is False
               and "permission-optional-not-granted" in (probe2.get("error") or ""), probe2)

            unsupported = call("POST", "/extensions/optional-permissions", {
                "id": hit["id"], "action": "grant", "permission": "history"})
            undeclared = call("POST", "/extensions/optional-permissions", {
                "id": hit["id"], "action": "grant", "permission": "downloads"})
            hostlike = call("POST", "/extensions/optional-permissions", {
                "id": hit["id"], "action": "grant", "permission": "<all_urls>"})
            unknown_plugin = call("POST", "/extensions/optional-permissions", {
                "id": "00000000-0000-4000-8000-000000000000",
                "action": "grant", "permission": "storage"})
            ok("不支持/未声明/host pattern/不存在插件返回稳定错误码",
               unsupported.get("code") == "permission-unsupported"
               and undeclared.get("code") == "optional-not-declared"
               and hostlike.get("code") == "invalid-optional-permission"
               and unknown_plugin.get("code") == "plugin-not-found",
               (unsupported, undeclared, hostlike, unknown_plugin))

            check = call("POST", "/extensions/capabilities/check", {
                "permissions": ["tabs"], "optionalPermissions": ["storage", "alarms"],
                "grantedPermissions": ["storage"]})
            assessment = check.get("assessment") or {}
            ok("能力预检接受 grantedPermissions 并排除已授予项",
               check.get("ok") is True
               and assessment.get("optionalGranted") == ["storage"]
               and assessment.get("optionalUngranted") == ["alarms"]
               and "optionalPermissionsNotGranted" in (assessment.get("warnings") or []),
               assessment)

            disabled = call("POST", "/plugins/setEnabled", {"id": hit["id"], "enabled": False})
            enabled = call("POST", "/plugins/setEnabled", {"id": hit["id"], "enabled": True})
            # 授予、禁用/启用后仍保留（重新授一次再切换更明确）
            call("POST", "/extensions/optional-permissions", {
                "id": hit["id"], "action": "grant", "permission": "alarms"})
            call("POST", "/plugins/setEnabled", {"id": hit["id"], "enabled": False})
            call("POST", "/plugins/setEnabled", {"id": hit["id"], "enabled": True})
            after_toggle = wait_plugin(name)
            ok("禁用再启用保留已授予可选权限",
               disabled.get("ok") is not False and enabled.get("ok") is not False
               and after_toggle
               and set(after_toggle.get("optionalGrantedPermissions") or []) >= {"alarms"},
               after_toggle)

            legacy_name = f"Legacy Opt {tag}"
            legacy = call("POST", "/plugins/add", {
                "name": legacy_name, "js": "globalThis.__legacy = 1;", "patterns": ["*"],
                "background": "chrome.tabs.query({}, function(tabs){ window.__optResult = {"
                              " ok: !chrome.runtime.lastError,"
                              " error: chrome.runtime.lastError ? chrome.runtime.lastError.message : null"
                              " }; });"})
            legacy_id = legacy.get("id")
            if legacy_id:
                plugin_ids.append(legacy_id)
                time.sleep(.3)
                legacy_summary = next((p for p in (call("GET", "/plugins").get("plugins") or [])
                                       if p.get("id") == legacy_id), {})
                ok("legacy 旧包无 permissions 时保持 legacyMode",
                   legacy_summary.get("legacyMode") is True
                   and (legacy_summary.get("capabilitySummary") or {}).get("legacyMode") is True,
                   legacy_summary)

        snap = call("GET", "/panel/snapshot?name=extensionoptionalpermissions")
        ok("extensionoptionalpermissions 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", ""))
           and os.path.getsize(snap.get("path", "")) > 1000, snap)
    finally:
        for ident in plugin_ids:
            try:
                call("POST", "/plugins/remove", {"id": ident})
            except Exception:
                pass
        shutil.rmtree(folder, ignore_errors=True)
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
