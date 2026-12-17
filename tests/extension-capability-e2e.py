#!/usr/bin/env python3
"""扩展能力契约/运行时闸门 E2E（v0.9.36 B-06）。

覆盖：能力矩阵与 manifest 评估、legacy 旧包标记、未声明权限运行时拒绝、
声明权限放行、仅可选未授予拒绝、能力桥/插件摘要字段与快照。
用法：python3 tests/extension-capability-e2e.py（run-targeted extension-capability）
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


def make_package(folder, name, permissions=None, optional=None):
    manifest = {
        "manifest_version": 3,
        "name": name,
        "version": "1.0",
        "background": {"service_worker": "bg.js"},
    }
    if permissions is not None:
        manifest["permissions"] = permissions
    if optional is not None:
        manifest["optional_permissions"] = optional
    bg = (
        "chrome.tabs.query({}, function(tabs){"
        " window.__gateResult = {"
        "  ok: !chrome.runtime.lastError,"
        "  error: chrome.runtime.lastError ? chrome.runtime.lastError.message : null,"
        "  count: tabs ? tabs.length : -1"
        " }; });"
    )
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
        time.sleep(0.25)
    return None


def gate_probe(plugin_id, timeout=6):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        raw = call("POST", "/plugins/bg-eval", {
            "id": plugin_id,
            "js": "JSON.stringify(window.__gateResult || null)"}).get("result")
        try:
            last = json.loads(raw) if isinstance(raw, str) and raw else None
        except Exception:
            last = None
        if last is not None:
            return last
        time.sleep(0.25)
    return last


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-ext-capability-"))
    tag = f"cap-{int(time.time())}"
    plugin_ids = []
    try:
        matrix = call("GET", "/extensions/capabilities")
        rows = matrix.get("matrix") or []
        by_id = {r.get("permission"): r for r in rows}
        ok("能力矩阵桥返回支持/强制/站点范围/风险",
           matrix.get("ok") is True and len(rows) >= 18
           and by_id.get("storage", {}).get("supported") is True
           and by_id.get("scripting", {}).get("hostScoped") is True
           and by_id.get("history", {}).get("supported") is False
           and "runtimeEnforced" in by_id.get("tabs", {})
           and "risk" in by_id.get("cookies", {}), matrix)

        checked = call("POST", "/extensions/capabilities/check", {
            "manifest": {
                "permissions": ["storage", "tabs", "nativeMessaging", "noSuchPermission"],
                "host_permissions": ["<all_urls>"],
                "optional_permissions": ["bookmarks"],
            }})
        assessment = checked.get("assessment") or {}
        ok("manifest 评估：不支持/可选未授予/全站警告/强制清单一览",
           checked.get("ok") is True and assessment.get("legacyMode") is False
           and assessment.get("unsupported") == ["bookmarks", "nativeMessaging", "noSuchPermission"]
           and assessment.get("optionalUngranted") == ["bookmarks"]
           and set(assessment.get("runtimeEnforced") or []) == {"storage", "tabs"}
           and set(assessment.get("warnings") or []) >= {
               "allSitesHostAccess", "unsupportedPermissions", "optionalPermissionsNotGranted"}
           and len(assessment.get("rows") or []) == 5, assessment)

        explicit = call("POST", "/extensions/capabilities/check", {
            "permissions": ["storage"], "hostPermissions": [],
            "optionalPermissions": []})
        ea = explicit.get("assessment") or {}
        ok("新包空声明/显式声明不进入 legacyMode",
           explicit.get("ok") is True and ea.get("legacyMode") is False
           and ea.get("unsupported") == [] and ea.get("optionalUngranted") == [], ea)

        name_declared = f"Declared {tag}"
        name_undeclared = f"Undeclared {tag}"
        name_optional = f"Optional {tag}"
        name_legacy = f"Legacy {tag}"

        pkg_declared = make_package(folder, name_declared, permissions=["tabs"])
        installed = call("POST", "/plugins/install-msex", {"path": str(pkg_declared), "trust": True})
        ok("安装声明 tabs 的扩展", installed.get("ok") is not False, installed)
        hit_declared = wait_plugin(name_declared)
        if hit_declared:
            plugin_ids.append(hit_declared["id"])
            ok("插件摘要回显 capability/legacy/强制权限",
               hit_declared.get("legacyMode") is False
               and "tabs" in (hit_declared.get("runtimeEnforcedPermissions") or [])
               and (hit_declared.get("capabilitySummary") or {}).get("legacyMode") is False,
               hit_declared)
            probe1 = gate_probe(hit_declared["id"])
            ok("已声明 tabs：运行时允许查询", probe1 and probe1.get("ok") is True
               and probe1.get("count", -1) >= 1, probe1)

        pkg_undeclared = make_package(folder, name_undeclared, permissions=[])
        installed_u = call("POST", "/plugins/install-msex", {"path": str(pkg_undeclared), "trust": True})
        ok("安装未声明权限的新扩展", installed_u.get("ok") is not False, installed_u)
        hit_u = wait_plugin(name_undeclared)
        if hit_u:
            plugin_ids.append(hit_u["id"])
            probe2 = gate_probe(hit_u["id"])
            ok("新包未声明 tabs：运行时闸门拒绝 permission-not-declared",
               probe2 and probe2.get("ok") is False
               and "permission-not-declared" in (probe2.get("error") or ""), probe2)

        pkg_optional = make_package(folder, name_optional, permissions=[], optional=["tabs"])
        installed_o = call("POST", "/plugins/install-msex", {"path": str(pkg_optional), "trust": True})
        ok("安装仅声明可选权限的新扩展", installed_o.get("ok") is not False, installed_o)
        hit_o = wait_plugin(name_optional)
        if hit_o:
            plugin_ids.append(hit_o["id"])
            probe3 = gate_probe(hit_o["id"])
            ok("仅可选权限未授予：运行时拒绝 permission-optional-not-granted",
               probe3 and probe3.get("ok") is False
               and "permission-optional-not-granted" in (probe3.get("error") or ""), probe3)

        legacy = call("POST", "/plugins/add", {
            "name": name_legacy, "js": "globalThis.__legacy = 1;",
            "patterns": ["*"],
            "background": "chrome.tabs.query({}, function(tabs){"
                          " window.__gateResult = {"
                          "  ok: !chrome.runtime.lastError,"
                          "  error: chrome.runtime.lastError ? chrome.runtime.lastError.message : null,"
                          "  count: tabs ? tabs.length : -1 }; });"})
        legacy_id = legacy.get("id")
        if legacy_id:
            plugin_ids.append(legacy_id)
            time.sleep(0.5)
            plugins = call("GET", "/plugins").get("plugins") or []
            legacy_summary = next((p for p in plugins if p.get("id") == legacy_id), {})
            probe4 = gate_probe(legacy_id)
            ok("旧式插件（permissions=nil）保持 legacyMode 且运行时兼容放行",
               legacy_summary.get("legacyMode") is True
               and (legacy_summary.get("capabilitySummary") or {}).get("legacyMode") is True
               and probe4 and probe4.get("ok") is True, (legacy_summary, probe4))

        snap = call("GET", "/panel/snapshot?name=extensioncapabilities")
        ok("extensioncapabilities 快照产出 PNG",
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
