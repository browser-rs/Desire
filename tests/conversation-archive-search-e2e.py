#!/usr/bin/env python3
"""跨会话归档检索 E2E（v0.9.3 件 2-1）：压缩归档里的原话，搜索/读取/工具/语义都能找到。

做法：写入一份会话 + 伴生 `.archive.json`（封闭实例 dataDir/storage），重启同一
dataDir 的实例 → 归档只在盘上、不在活消息里。然后断言：
  · `/conversations/search` 命中归档并带 `matchedIn=archive` / `archived=true`；
  · 活消息命中的 `matchedIn` 保持 `message`（无归档回归不变）；
  · `readConversation` 工具输出含 `[archived]` 标记与原话；
  · `searchConversations` 工具输出带 `archived`；
  · 语义源重建后会话条目包含归档消息（`/index/status` 计数）。
不调用付费模型。

前置：封闭实例在跑（run-targeted 起；脚本中途会优雅重启同一实例）。
用法：python3 tests/conversation-archive-search-e2e.py
      （或 bash tests/run-targeted.sh archive-search）
"""

import json
import pathlib
import subprocess
import sys
import time
import urllib.parse
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import (dev_bundle, instance_data_dir, launch_dev_instance,
                       quit_dev_instance, state)  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []
# 2001-01-01 参考秒（DiskStore 用默认 JSONEncoder 日期口径）。
REFERENCE_EPOCH = 978307200.0
# 封闭实例的偏好域（Automation 独立域，不碰用户偏好）。
PREFS_DOMAIN = "me.siwi.Desire.automation"
SEMANTIC_SOURCES_KEY = "semantic.index.sources"


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=180):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def message(mid, role, content, stamp):
    return {"id": str(mid), "role": role, "content": content, "createdAt": stamp}


def wait_index(timeout=120):
    deadline = time.time() + timeout
    last = {}
    while time.time() < deadline:
        last = call("GET", "/index/status")
        if not last.get("building") and last.get("lastError") in (None, ""):
            return last
        time.sleep(1)
    return last


def main() -> int:
    data_dir = instance_data_dir()
    if not data_dir:
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    bundle = dev_bundle()
    if not bundle:
        print("✗ 找不到开发实例的 bundle 路径")
        return 2

    tag = uuid.uuid4().hex[:8]
    conversation_id = uuid.uuid4()
    archived_marker = f"ARCHIVE-ONLY-ZEPHYR-{tag}"
    live_marker = f"LIVE-ONLY-COMET-{tag}"
    title = f"归档检索 E2E {tag}"
    now = time.time() - REFERENCE_EPOCH
    storage = pathlib.Path(data_dir) / "storage"
    live = {
        "id": str(conversation_id),
        "title": title,
        "createdAt": now,
        "updatedAt": now,
        "messages": [
            message(uuid.uuid4(), "user", f"普通活消息 {live_marker}", now),
            message(uuid.uuid4(), "assistant", "最近一条回复：好的", now),
        ],
    }
    archive = [
        message(uuid.uuid4(), "user", f"上次讨论的方案代号 {archived_marker}，结论先做只读", now - 86400),
        message(uuid.uuid4(), "assistant", "归档回复：方案细节已记录，下一步做写回", now - 86300),
    ]

    conv_file = storage / f"conversation-{conversation_id}.json"
    archive_file = storage / f"conversation-{conversation_id}.archive.json"
    try:
        # 1) 停实例 → 写入会话与伴生归档 → 用同一 dataDir 重启（档案只在盘上）。
        if not quit_dev_instance():
            print("✗ 开发实例未能优雅退出")
            return 2
        # 语义源默认不含会话（隐私）；本用例临时打开 conversation 源。
        subprocess.run(["defaults", "write", PREFS_DOMAIN, SEMANTIC_SOURCES_KEY, "-array",
                        "history", "bookmark", "excerpt", "highlight", "conversation"],
                       capture_output=True)
        storage.mkdir(parents=True, exist_ok=True)
        conv_file.write_text(json.dumps(live, ensure_ascii=False), encoding="utf-8")
        archive_file.write_text(json.dumps(archive, ensure_ascii=False), encoding="utf-8")
        if launch_dev_instance(bundle, data_dir) is None:
            print("✗ 实例重启后桥未就绪")
            return 2

        # 2) 归档命中（标题不命中，只在归档正文里）。
        found = call("GET", "/conversations/search?q=" + archived_marker)
        hits = found.get("hits") or []
        hit = next((h for h in hits
                    if str(h.get("id", "")).lower() == str(conversation_id).lower()), None)
        ok("归档正文可搜到", hit is not None, found)
        if hit:
            ok("命中标记 archived", hit.get("matchedIn") == "archive" and hit.get("archived") is True, hit)
            ok("归档计数", hit.get("archivedCount") == 2, hit)
            ok("摘要来自归档原文", archived_marker in (hit.get("snippet") or ""), hit.get("snippet"))

        # 3) 活消息命中口径不变（无归档时输出逐字节一致的回归面）。
        live_found = call("GET", "/conversations/search?q=" + live_marker)
        live_hit = next((h for h in (live_found.get("hits") or [])
                         if str(h.get("id", "")).lower() == str(conversation_id).lower()), None)
        ok("活消息命中", live_hit is not None, live_found)
        if live_hit:
            ok("活消息 matchedIn=message", live_hit.get("matchedIn") == "message", live_hit)
            ok("活消息 archived=false", live_hit.get("archived") is False, live_hit)

        # 4) 读取工具：归档段带 [archived] 标记与原话。
        chain = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "readConversation", "args": {"id": str(conversation_id)},
        }]})
        text = chain.get("text") or ""
        ok("readConversation 成功", chain.get("ok") is True, text[:200])
        ok("读取含归档原话", archived_marker in text, text[:300])
        ok("读取带 archived 标记", "[archived]" in text, text[:300])
        ok("读取含活消息", live_marker in text, text[:300])

        # 5) 检索工具输出带 archived 字段。
        tool = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "searchConversations", "args": {"query": archived_marker},
        }]})
        tool_text = tool.get("text") or ""
        ok("searchConversations 命中归档", archived_marker in tool_text, tool_text[:300])
        ok("工具输出带 archived", '"archived" : true' in tool_text or '"archived": true' in tool_text,
           tool_text[:300])

        # 6) 语义源：重建 conversation 源后条目包含归档（2 活中 1 有正文 + 2 归档）。
        call("POST", "/index/rebuild", {"source": "conversation"})
        status = wait_index()
        source_rows = status.get("sources") or []
        row = next((s for s in source_rows if s.get("source") == "conversation"), None)
        ok("语义源重建完成", row is not None, status)
        if row:
            ok("会话语义条目含归档（≥3）", (row.get("items") or 0) >= 3, row)
        semantic = call("GET", "/search/semantic?q=" + urllib.parse.quote("下一步做写回")
                        + "&source=conversation&limit=50")
        sem_hits = semantic.get("hits") or []
        ok("语义检索能返回会话条目", len(sem_hits) > 0, semantic)
        ok("语义命中指向本会话",
           any(str(conversation_id).lower() in json.dumps(h, ensure_ascii=False).lower()
              for h in sem_hits),
           sem_hits[:2])
    finally:
        # 只清本脚本创建的会话（id 自己记着）与索引脏数据。
        try:
            call("POST", "/conversations/delete", {"ids": [str(conversation_id)]})
        except Exception:
            pass
        subprocess.run(["defaults", "delete", PREFS_DOMAIN, SEMANTIC_SOURCES_KEY],
                       capture_output=True)
        for path in (conv_file, archive_file):
            try:
                path.unlink(missing_ok=True)
            except OSError:
                pass

    passed = sum(1 for _, value in checks if value)
    print(f"\n跨会话归档检索 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
