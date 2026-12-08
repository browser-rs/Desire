#!/usr/bin/env python3
"""会话回收站 E2E（v0.9.4 件 2-1）：软删→列表/搜索消失→恢复（归档在）→永久删除；
启动时清理 30 天前的回收站项。

写入会话文件后重启同一 dataDir（与归档检索 E2E 同一手法），全程只操作自己
创建的 id。前置：封闭实例（脚本中途优雅重启）。
用法：python3 tests/conversation-trash-e2e.py
      （或 bash tests/run-targeted.sh conversation-trash）
"""

import json
import pathlib
import sys
import time
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import (dev_bundle, instance_data_dir, launch_dev_instance,  # noqa: E402
                       quit_dev_instance)

BASE = "http://127.0.0.1:8799"
REFERENCE_EPOCH = 978307200.0
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def message(mid, role, content, stamp):
    return {"id": str(mid), "role": role, "content": content, "createdAt": stamp}


def conversation(cid, title, content, deleted_at=None):
    now = time.time() - REFERENCE_EPOCH
    row = {
        "id": str(cid), "title": title, "createdAt": now, "updatedAt": now,
        "messages": [message(uuid.uuid4(), "user", content, now)],
    }
    if deleted_at is not None:
        row["deletedAt"] = deleted_at
    return row


def active_ids():
    rows = call("GET", "/conversations?limit=200").get("conversations") or []
    return {str(r.get("id", "")).upper() for r in rows}


def trash_ids():
    rows = call("GET", "/conversations/trash").get("trash") or []
    return {str(r.get("id", "")).upper() for r in rows}


def main() -> int:
    data_dir = instance_data_dir()
    bundle = dev_bundle()
    if not data_dir or not bundle:
        print("✗ 需要封闭实例与开发 bundle")
        return 2
    storage = pathlib.Path(data_dir) / "storage"
    tag = uuid.uuid4().hex[:6]
    keep = uuid.uuid4()
    purge = uuid.uuid4()
    expired = uuid.uuid4()
    files = {
        keep: storage / f"conversation-{keep}.json",
        purge: storage / f"conversation-{purge}.json",
        expired: storage / f"conversation-{expired}.json",
    }
    archive = storage / f"conversation-{keep}.archive.json"
    try:
        if not quit_dev_instance():
            print("✗ 实例未能优雅退出")
            return 2
        storage.mkdir(parents=True, exist_ok=True)
        files[keep].write_text(json.dumps(conversation(
            keep, f"回收站保留 {tag}", f"KEEP-MARKER-{tag}"), ensure_ascii=False),
            encoding="utf-8")
        files[purge].write_text(json.dumps(conversation(
            purge, f"回收站清除 {tag}", f"PURGE-MARKER-{tag}"), ensure_ascii=False),
            encoding="utf-8")
        old = time.time() - REFERENCE_EPOCH - 31 * 86_400
        files[expired].write_text(json.dumps(conversation(
            expired, f"过期回收站 {tag}", "EXPIRED-MARKER", deleted_at=old),
            ensure_ascii=False), encoding="utf-8")
        archive.write_text(json.dumps([
            message(uuid.uuid4(), "assistant", f"ARCHIVE-MARKER-{tag}",
                    time.time() - REFERENCE_EPOCH - 3600)
        ], ensure_ascii=False), encoding="utf-8")
        if launch_dev_instance(bundle, data_dir, wait=60) is None:
            print("✗ 实例重启后桥未就绪")
            return 2

        deadline = time.time() + 5
        while files[expired].exists() and time.time() < deadline:
            time.sleep(0.2)
        ok("过期回收站项启动即清理", not files[expired].exists())
        active = active_ids()
        ok("两个活跃会话可见",
           str(keep).upper() in active and str(purge).upper() in active, active)

        trashed = call("POST", "/conversations/trash", {"ids": [str(keep)]})
        ok("软删除成功", trashed.get("ok") is True, trashed)
        ok("列表中消失", str(keep).upper() not in active_ids())
        ok("回收站可见", str(keep).upper() in trash_ids())
        ok("活档与归档都保留", files[keep].is_file() and archive.is_file())
        search = call("GET", f"/conversations/search?q=KEEP-MARKER-{tag}")
        ok("搜索不含回收站会话", (search.get("count") or 0) == 0, search)

        restored = call("POST", "/conversations/restore", {"ids": [str(keep)]})
        ok("恢复成功", restored.get("ok") is True, restored)
        ok("恢复后回到列表", str(keep).upper() in active_ids())
        ok("恢复后不在回收站", str(keep).upper() not in trash_ids())
        saved = json.loads(files[keep].read_text(encoding="utf-8"))
        ok("恢复清除 deletedAt", saved.get("deletedAt") is None and archive.is_file())

        call("POST", "/conversations/trash", {"ids": [str(purge)]})
        purged = call("POST", "/conversations/purge", {"ids": [str(purge)]})
        ok("永久删除成功", purged.get("ok") is True, purged)
        deadline = time.time() + 5
        while files[purge].exists() and time.time() < deadline:
            time.sleep(0.2)
        ok("永久删除移除活档与回收站",
           not files[purge].exists() and str(purge).upper() not in trash_ids())
    finally:
        try:
            call("POST", "/conversations/delete", {"ids": [str(keep), str(purge), str(expired)]})
        except Exception:
            pass
        for path in list(files.values()) + [archive]:
            try:
                path.unlink(missing_ok=True)
            except OSError:
                pass

    passed = sum(1 for _, value in checks if value)
    print(f"\n会话回收站 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
