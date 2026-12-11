#!/usr/bin/env python3
"""任务模板导入/导出 E2E（v0.9.18 ④-1）。

只走桥：建模板 → 导出（新文件、回执不含 argv）→ 删除 → 导入（keep/both/replace）
→ 坏 JSON / 版本不兼容 / shell 模板拒绝；导入不自动运行。清理只删本脚本建的模板。

用法：python3 tests/job-template-share-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import json
import pathlib
import shutil
import sys
import time
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []
created_ids = []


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


def templates():
    return call("GET", "/jobs/templates").get("templates") or []


def save(name, tool="/bin/echo", args=None):
    return call("POST", "/jobs/templates", {
        "name": name, "tool": tool, "args": args or ["hello"]})


def delete_by_name(name):
    call("POST", "/jobs/templates", {"action": "delete", "name": name})


def main() -> int:
    guard_single_dev_instance()
    data_dir = instance_data_dir()
    if not data_dir:
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(data_dir) / "Automation" / f"job-share-{uuid.uuid4().hex[:8]}"
    folder.mkdir(parents=True, exist_ok=True)
    export_path = folder / "templates.json"
    base_name = f"E2E-Share-{uuid.uuid4().hex[:6]}"
    both_name = f"{base_name} (2)"
    try:
        saved = save(base_name)
        ok("建模板", saved.get("ok") is True, saved)
        exported = call("POST", "/jobs/templates", {
            "action": "export", "path": str(export_path)})
        ok("导出成功", exported.get("ok") is True and export_path.is_file(), exported)
        raw = export_path.read_text(encoding="utf-8")
        payload = json.loads(raw)
        ok("版本化信封", payload.get("version") == 1 and payload.get("templates"))
        ok("回执不回显 argv", "args" not in exported and "/bin/echo" not in json.dumps(exported),
           exported)
        ok("导出文件含 argv", any(t.get("name") == base_name for t in payload["templates"]))

        delete_by_name(base_name)
        ok("删除后不在列表", all(t.get("name") != base_name for t in templates()))

        imported = call("POST", "/jobs/templates", {
            "action": "import", "path": str(export_path)})
        ok("导入 keep 成功", imported.get("ok") is True and imported.get("imported") == 1,
           imported)
        ok("导入后列表出现", any(t.get("name") == base_name for t in templates()))
        jobs = call("GET", "/jobs?limit=200").get("jobs") or []
        ok("导入不自动运行", all(j.get("title") != base_name for j in jobs), str(jobs)[:200])

        again = call("POST", "/jobs/templates", {
            "action": "import", "path": str(export_path)})
        ok("重复导入 keep 跳过", again.get("imported") == 0 and again.get("skipped") >= 1,
           again)

        both = call("POST", "/jobs/templates", {
            "action": "import", "path": str(export_path), "mode": "both"})
        ok("导入 both 成功", both.get("imported") == 1, both)
        names = [t.get("name") for t in templates()]
        ok("both 生成重名后缀", both_name in names, str(names))

        replaced = call("POST", "/jobs/templates", {
            "action": "import", "path": str(export_path), "mode": "replace"})
        ok("导入 replace 成功", replaced.get("imported") == 1, replaced)
        same_name = [t for t in templates() if t.get("name") == base_name]
        ok("replace 不产生重复", len(same_name) == 1, str(same_name))

        bad = folder / "bad.json"
        bad.write_text("{not json", encoding="utf-8")
        bad_result = call("POST", "/jobs/templates", {
            "action": "import", "path": str(bad)})
        ok("坏 JSON 拒绝", bad_result.get("ok") is not True and bool(bad_result.get("error")),
           bad_result)

        future = folder / "future.json"
        future.write_text(json.dumps({"version": 2, "exportedAt": 0, "templates": []}),
                          encoding="utf-8")
        future_result = call("POST", "/jobs/templates", {
            "action": "import", "path": str(future)})
        ok("未知版本拒绝", "version" in (future_result.get("error") or "").lower(),
           future_result)

        shell = folder / "shell.json"
        shell.write_text(json.dumps({
            "version": 1, "exportedAt": 0,
            "templates": [{
                "id": str(uuid.uuid4()), "name": f"E2E-Shell-{uuid.uuid4().hex[:4]}",
                "tool": "/bin/bash", "args": ["-c", "echo hi"],
                "timeoutMinutes": 60, "maxAttempts": 1,
                "retryOn": "nonZero", "priority": "normal", "createdAt": 0,
            }],
        }), encoding="utf-8")
        shell_result = call("POST", "/jobs/templates", {
            "action": "import", "path": str(shell)})
        ok("shell 模板拒绝", shell_result.get("imported") == 0
           and shell_result.get("skipped") == 1, shell_result)

        exists = call("POST", "/jobs/templates", {
            "action": "export", "path": str(export_path)})
        ok("导出不覆盖已有文件", exists.get("ok") is not True, exists)
    finally:
        for template in templates():
            if template.get("name") in (base_name, both_name):
                created_ids.append(template.get("id"))
                delete_by_name(template.get("name"))
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\n任务模板分享 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
