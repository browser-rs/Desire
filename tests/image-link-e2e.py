#!/usr/bin/env python3
"""ImagePro 链接智能对象 E2E（v0.9.15 ⑥-1）：本地 PNG，不联网。

覆盖：link → smartsource linked；源文件变化 → changed；update → unchanged；
missing 后 Relink 可恢复。使用桥的 ImagePro 命令 API。
用法：python3 tests/image-link-e2e.py
"""

import base64
import json
import pathlib
import shutil
import sys
import tempfile
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
PNG1 = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMB/axKm4sAAAAASUVORK5CYII=")
PNG2 = PNG1 + b"\0"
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


def edit(body):
    return call("POST", "/image/edit", body)


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-image-link-"))
    file = folder / "linked.png"
    file.write_bytes(PNG1)
    try:
        opened = call("POST", "/open-file", {"path": str(file)})
        ok("打开图片", opened.get("ok") is not False, opened)
        time.sleep(0.8)
        linked = edit({"action": "layer", "op": "smart", "mode": "link",
                       "path": str(file), "file": str(file)})
        ok("建立链接源", linked.get("ok") is True
           and linked.get("kind") == "linked", linked)

        source = edit({"action": "layer", "op": "smartsource", "file": str(file)})
        ok("初始 unchanged", source.get("status") == "unchanged", source)
        ok("回显链接路径", source.get("linkedPath") == str(file), source)

        file.write_bytes(PNG2)
        changed = edit({"action": "layer", "op": "smartsource", "file": str(file)})
        ok("源变化 → changed", changed.get("status") == "changed", changed)
        updated = edit({"action": "layer", "op": "smart", "mode": "update", "file": str(file)})
        ok("Update 后 unchanged", updated.get("status") == "unchanged", updated)

        file.unlink()
        missing = edit({"action": "layer", "op": "smartsource", "file": str(file)})
        ok("源删除 → missing", missing.get("status") == "missing", missing)
        file.write_bytes(PNG1)
        relinked = edit({"action": "layer", "op": "smart", "mode": "relink",
                         "path": str(file), "file": str(file)})
        ok("Relink 恢复", relinked.get("ok") is True
           and relinked.get("status") == "unchanged", relinked)
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nImage linked source E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
