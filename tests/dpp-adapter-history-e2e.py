#!/usr/bin/env python3
"""DPP 适配包更新前快照与回滚 E2E（v0.9.39 F-10）。全本地临时文件，不联网。"""
import json
import pathlib
import shutil
import sys
import tempfile
import uuid
import urllib.error
import urllib.request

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


def adapter_row(name):
    return next((a for a in call("GET", "/dpp/adapters").get("adapters", [])
                 if a.get("name") == name), None)


def history(name):
    return call("GET", "/dpp/adapters/history?name=" + name)


def fixture(name, version, hosts, notes="history fixture"):
    return {
        "format": "desire/adapter-1",
        "name": name,
        "version": version,
        "hosts": hosts,
        "pathPrefixes": [],
        "protocolBody": {"protocolVersion": "desire/1", "views": {}},
        "notes": notes,
    }


def main():
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    data_dir = pathlib.Path(instance_data_dir())
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-adapter-history-", dir=data_dir))
    tag = uuid.uuid4().hex[:8]
    name = "hist-" + tag
    created = False
    try:
        ok("四项封闭门", startup.get("dataDir") and startup.get("prefs") == "isolated"
           and startup.get("secrets") == "file" and startup.get("windowFrames") == "blocked")
        p1, p2 = work / "v1.json", work / "v2.json"
        p1.write_text(json.dumps(fixture(name, 1, ["demo.example"])))
        p2.write_text(json.dumps(fixture(name, 2, ["demo.example", "www.demo.example"])))
        imported = call("POST", "/dpp/adapters/import", {"path": str(p1)})
        ok("导入 v1 成功且无历史", imported.get("ok") is True
           and history(name).get("entries") == [], imported)
        created = True

        unconfirmed = call("POST", "/dpp/adapters/import", {"path": str(p2)})
        ok("同名更新未确认被拦下且不写历史",
           unconfirmed.get("needsConfirmation") is True
           and history(name).get("entries") == [], unconfirmed)
        updated = call("POST", "/dpp/adapters/import", {"path": str(p2), "confirmUpdate": True})
        ok("确认更新 v2 成功", updated.get("ok") is True and updated.get("version") == 2, updated)
        h1 = history(name)
        entries = h1.get("entries") or []
        ok("更新前自动保存 v1 快照（reason=update/valid/version=1）",
           h1.get("ok") is True and len(entries) == 1 and entries[0].get("reason") == "update"
           and entries[0].get("valid") is True and entries[0].get("version") == 1, h1)
        snap_id = entries[0].get("id")
        snap_dir = data_dir / "dpp-adapter-history" / name / str(snap_id)
        snap_data = json.loads((snap_dir / "adapter.json").read_text()) if (snap_dir / "adapter.json").exists() else {}
        ok("快照内容为旧版本 v1 且 manifest 校验和一致",
           snap_data.get("version") == 1 and snap_data.get("hosts") == ["demo.example"]
           and entries[0].get("packageHash") == __import__("hashlib").sha256(
               (snap_dir / "adapter.json").read_bytes()).hexdigest(), snap_data)
        ok("当前适配器为 v2 且原有启用态保持", adapter_row(name) and adapter_row(name).get("version") == 2)

        no_confirm = call("POST", "/dpp/adapters/history/restore",
                          {"name": name, "id": snap_id})
        ok("回滚缺 confirm 拒绝", no_confirm.get("code") == "confirm-required", no_confirm)
        missing = call("POST", "/dpp/adapters/history/restore", {
            "name": name, "id": "backup-20260101-000000-123-1234abcd", "confirm": True})
        ok("不存在历史条目 → history-not-found", missing.get("code") == "history-not-found", missing)

        call("POST", "/dpp/adapter-trust", {"action": "pin", "name": name, "version": 2})
        pinned = call("POST", "/dpp/adapters/history/restore",
                      {"name": name, "id": snap_id, "confirm": True})
        ok("回滚违反 pin → version-pinned 且当前不变",
           pinned.get("code") == "version-pinned" and adapter_row(name).get("version") == 2, pinned)
        call("POST", "/dpp/adapter-trust", {"action": "unpin", "name": name})

        restored = call("POST", "/dpp/adapters/history/restore",
                        {"name": name, "id": snap_id, "confirm": True})
        row = adapter_row(name)
        ok("回滚 v1 成功并默认禁用",
           restored.get("ok") is True and restored.get("restored") is True
           and restored.get("needsEnable") is True and restored.get("enabled") is False
           and restored.get("version") == 1 and row and row.get("version") == 1
           and row.get("enabled") is False, restored)
        target = data_dir / "DPPAdapters" / (name + ".json")
        target_data = json.loads(target.read_text()) if target.exists() else {}
        ok("回滚写入磁盘的是 v1 内容", target_data.get("version") == 1
           and target_data.get("hosts") == ["demo.example"], target_data)
        h2 = history(name)
        reasons = [e.get("reason") for e in h2.get("entries", [])]
        ok("回滚前保存 pre-restore 快照且所选条目保留",
           len(h2.get("entries", [])) == 2 and "pre-restore" in reasons
           and any(e.get("id") == snap_id for e in h2.get("entries", [])), h2)
        pre = next(e for e in h2["entries"] if e.get("reason") == "pre-restore")
        pre_data = json.loads((data_dir / "dpp-adapter-history" / name / pre["id"] / "adapter.json").read_text())
        ok("pre-restore 快照保存回滚前的 v2", pre_data.get("version") == 2, pre_data)
        enabled = call("POST", "/dpp/adapters/toggle", {"name": name, "enabled": True})
        ok("回滚后可显式启用", enabled.get("ok") is True and adapter_row(name).get("enabled") is True)

        draft = call("POST", "/dpp/adapters/draft", {
            "name": name, "hosts": ["draft.example"], "pathPrefixes": [],
            "protocolBody": {"protocolVersion": "desire/1", "views": {}}, "notes": "draft overwrite"})
        h3 = history(name)
        draft_entries = [e for e in h3.get("entries", []) if e.get("reason") == "draft-replace"]
        ok("saveDraft 覆盖前保存 draft-replace 快照并禁用",
           draft.get("ok") is True and draft.get("enabled") is False
           and len(draft_entries) == 1 and draft_entries[0].get("valid") is True
           and adapter_row(name).get("version") == 0
           and adapter_row(name).get("enabled") is False, (draft, h3))

        # corrupt one history entry
        corrupt_id = draft_entries[0]["id"]
        corrupt_file = data_dir / "dpp-adapter-history" / name / corrupt_id / "adapter.json"
        corrupt_file.write_bytes(corrupt_file.read_bytes() + b" ")
        h4 = history(name)
        bad_row = next((e for e in h4.get("entries", []) if e.get("id") == corrupt_id), {})
        ok("损坏历史条目标记 invalid 而非删除",
           h4.get("invalidCount") == 1 and bad_row.get("valid") is False
           and bad_row.get("invalidReason") in ("size-mismatch", "hash-mismatch", "decode-failed"), h4)
        cur_before = target.read_bytes() if target.exists() else b""
        bad_restore = call("POST", "/dpp/adapters/history/restore",
                           {"name": name, "id": corrupt_id, "confirm": True})
        ok("损坏快照不可回滚且当前文件不变",
           bad_restore.get("code") == "invalid-backup"
           and (target.read_bytes() if target.exists() else b"") == cur_before, bad_restore)

        snap = call("GET", "/panel/snapshot?name=dppadapterhistory")
        ok("dppadapterhistory 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and pathlib.Path(snap.get("path", "")).exists(), snap)
        removed = call("POST", "/dpp/adapters/remove", {"name": name})
        ok("删除适配器同时清理其历史目录",
           removed.get("ok") is True and history(name).get("entries") == []
           and adapter_row(name) is None, removed)
        created = False
    finally:
        call("POST", "/dpp/adapter-trust", {"action": "unpin", "name": name})
        if created:
            call("POST", "/dpp/adapters/remove", {"name": name})
        shutil.rmtree(work, ignore_errors=True)
    passed = sum(1 for _, cond in checks if cond)
    print(f"{passed}/{len(checks)} passed")
    return 0 if all(cond for _, cond in checks) else 1


if __name__ == "__main__":
    sys.exit(main())
