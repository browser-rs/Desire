#!/usr/bin/env python3
"""W-19 任务/工作流配置迁移包 E2E（v0.9.47）。

导出脱敏 pack → preview（new/skip/rename）→ confirm-required 零写入 →
篡改 pack-changed → confirm 导入任务保持禁用 → 冲突 skip/rename 预览 →
清理任务/文件；快照 automationpack。不占前台。
"""
import json
import pathlib
import shutil
import sys
import tempfile
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = __import__("urllib.request").request.build_opener(
    __import__("urllib.request").request.ProxyHandler({}))
import urllib.error  # noqa: E402
import urllib.request  # noqa: E402
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:500]}"), flush=True)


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


def task_rows():
    exported = call("GET", "/agent/tasks/export")
    raw = exported.get("json")
    if isinstance(raw, str):
        try:
            data = json.loads(raw)
        except Exception:
            return []
        if isinstance(data, dict):
            data = data.get("tasks") or []
        return data if isinstance(data, list) else []
    return []


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例")
        return 2
    temp = pathlib.Path(tempfile.mkdtemp(prefix="automation-pack-e2e-"))
    pack_path = temp / "pack.json"
    tampered = temp / "tampered.json"
    tag = uuid.uuid4().hex[:6]
    name = f"W19 Export Task {tag}"
    renamed = f"{name} (2)"
    created = False
    try:
        made = call("POST", "/agent/tasks/create",
                    {"name": name, "prompt": "summarize", "minutes": 60})
        ok("W-19 创建测试任务", made.get("ok") is True, made)
        created = True
        exp = call("POST", "/automation/pack/export", {"path": str(pack_path),
                                                       "includeTasks": True,
                                                       "includeWorkflows": False})
        ok("W-19 导出 pack", exp.get("ok") is True and pack_path.is_file()
           and exp.get("tasks", 0) >= 1 and len(exp.get("sha256") or "") == 64
           and bool(exp.get("packHash")), exp)
        raw = json.loads(pack_path.read_text(encoding="utf-8")) if pack_path.is_file() else {}
        ok("W-19 pack schema 与无绑定字段", raw.get("schema") == "desire-automation-pack/1"
           and "profileID" not in json.dumps(raw) and any(t.get("name") == name for t in raw.get("tasks", [])), raw.get("schema"))
        again = call("POST", "/automation/pack/export", {"path": str(pack_path),
                                                         "includeWorkflows": False})
        ok("W-19 导出不覆盖已有文件", again.get("ok") is False
           and again.get("code") == "output-exists", again)

        # remove task so the pack creates a new disabled task on apply
        call("POST", "/agent/tasks/remove", {"name": name})
        created = False
        prev = call("POST", "/automation/pack/preview", {"path": str(pack_path), "policy": "skip"})
        items = [t for t in prev.get("tasks", []) if t.get("name") == name]
        ok("W-19 preview new", prev.get("ok") is True and prev.get("valid") is True
           and items and items[0].get("action") == "new", prev)
        no_confirm = call("POST", "/automation/pack/apply", {"path": str(pack_path),
                                                             "policy": "skip"})
        ok("W-19 apply 必须 confirm", no_confirm.get("ok") is False
           and no_confirm.get("code") == "confirm-required", no_confirm)
        ok("W-19 confirm 缺失零写入", not any(t.get("name") == name for t in task_rows()))
        # tamper content -> pack-changed
        raw["tasks"][0]["prompt"] = "tampered"
        tampered.write_text(json.dumps(raw), encoding="utf-8")
        bad = call("POST", "/automation/pack/preview", {"path": str(tampered)})
        ok("W-19 篡改 pack-changed", bad.get("ok") is False
           and bad.get("code") == "pack-changed", bad)
        applied = call("POST", "/automation/pack/apply", {
            "path": str(pack_path), "policy": "skip", "confirm": True,
            "expectedPackHash": exp.get("packHash")})
        ok("W-19 应用导入", applied.get("ok") is True and name in (applied.get("tasks") or []),
           applied)
        rows = [t for t in task_rows() if t.get("name") == name]
        created = bool(rows)
        ok("W-19 导入任务默认禁用", rows and rows[0].get("isEnabled") is False, rows)
        # conflict preview skip/rename
        conflict = call("POST", "/automation/pack/preview", {"path": str(pack_path),
                                                             "policy": "skip"})
        items = [t for t in conflict.get("tasks", []) if t.get("name") == name]
        ok("W-19 冲突 skip 预览", items and items[0].get("action") == "skip"
           and any(name in w for w in conflict.get("warnings") or []), conflict)
        rename = call("POST", "/automation/pack/preview", {"path": str(pack_path),
                                                           "policy": "rename"})
        items = [t for t in rename.get("tasks", []) if t.get("name") == name]
        ok("W-19 冲突 rename 预览", items and items[0].get("action") == "rename"
           and items[0].get("finalName") == renamed, rename)
        bad_hash = call("POST", "/automation/pack/apply", {
            "path": str(pack_path), "policy": "skip", "confirm": True,
            "expectedPackHash": "0" * 64})
        ok("W-19 expectedPackHash 不符拒绝", bad_hash.get("ok") is False
           and bad_hash.get("code") == "pack-changed", bad_hash)
        missing = call("POST", "/automation/pack/preview", {"path": str(temp / "nope.json")})
        ok("W-19 缺失输入 invalid-input", missing.get("ok") is False
           and missing.get("code") == "invalid-input", missing)
        snap = call("GET", "/panel/snapshot?name=automationpack", timeout=60)
        ok("W-19 automationpack 快照", snap.get("path")
           and pathlib.Path(snap.get("path", "")).is_file()
           and snap.get("width", 0) >= 620 and snap.get("height", 0) >= 540, snap)
        passed = sum(1 for _, cond in checks if cond)
        print(f"\nautomation-pack E2E: {passed}/{len(checks)} passed")
        return 0 if passed == len(checks) else 1
    finally:
        if created:
            call("POST", "/agent/tasks/remove", {"name": name})
        shutil.rmtree(temp, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
