#!/usr/bin/env python3
r"""会话归档浏览与恢复 E2E（v0.9.27 ②-1）。

在隔离实例导入一条 live 会话（2 条消息）→ 直接写入伴生归档
`conversation-<id>.archive.json`（3 条：用户/助手含推理+工具调用/长工具结果，
其中一条与 live 同 id 验证去重）→ `GET /agent/archive` 列表/统计/搜索/预览截断 →
`POST /agent/archive/restore` 合并、备份 `.archive.json.bak`、删除归档 → 再次 restore 报错 →
写第二份归档后 `POST /agent/archive/clear` 留备份清空 → 无会话/未知窗口 error →
`agentarchive` 离屏快照。

用法：python3 tests/archive-browser-e2e.py（bash tests/run-targeted.sh archive-browser）
前置：封闭实例（run-targeted 起）。不占前台。
"""
import hashlib
import json
import pathlib
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
REF_EPOCH = 978307200.0  # Date(timeIntervalSinceReferenceDate:) 基准


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def epoch(offset):
    return time.time() - REF_EPOCH - offset


def msg(mid, role, content=None, offset=0, **extra):
    row = {"id": mid, "role": role, "createdAt": epoch(offset)}
    if content is not None:
        row["content"] = content
    row.update(extra)
    return row


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    data_dir = pathlib.Path(startup.get("dataDir") or "")
    if startup.get("prefs") != "isolated" or not data_dir.is_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    storage = data_dir / "storage"
    storage.mkdir(parents=True, exist_ok=True)
    live1 = str(uuid.uuid4()).upper()
    live2 = str(uuid.uuid4()).upper()
    arc_user = live1  # 与 live1 同 id：验证归档优先、不翻倍
    arc_asst = str(uuid.uuid4()).upper()
    arc_tool = str(uuid.uuid4()).upper()

    envelope = {
        "format": "desire-conversation/1",
        "exportedAt": epoch(10),
        "title": "E2E archive conversation",
        "messages": [
            msg(live1, "user", "Live question about gamma", 5),
            msg(live2, "assistant", "Live answer", 2),
        ],
    }
    imported = call("POST", "/agent/conversations/import",
                    {"json": json.dumps(envelope, ensure_ascii=False)})
    conv_id = imported.get("conversation") or ""
    ok("导入 live 会话并切换过去",
       imported.get("ok") is True and bool(conv_id), imported)
    if not conv_id:
        return 1
    # 导入会重映射消息 id：以导回 live 会话后的真实 id 为准（其中一条与归档同 id）
    live_msgs = call("GET", "/agent/messages").get("messages") or []
    if len(live_msgs) != 2:
        ok("导入后 live 会话有两条消息", False, live_msgs)
        return 1
    live1 = live_msgs[0].get("id")
    live2 = live_msgs[1].get("id")
    arc_user = live1

    long_tool = ("TOOL-LONG-START " + "abcdefghij " * 28 + "TOOL-LONG-END")
    archived = [
        msg(arc_user, "user", "Archived question about ALPHA_TOKEN", 30),
        msg(arc_asst, "assistant", None, 20,
            reasoning="Let me think about reasoning-token for ALPHA_TOKEN",
            toolCalls=[{"id": "call_a1", "type": "function",
                        "function": {"name": "readFile",
                                     "arguments": json.dumps({"path": "/tmp/archived-notes.md"})}}]),
        msg(arc_tool, "tool", long_tool, 10,
            toolCallId="call_a1", toolName="readFile"),
    ]
    archive_path = storage / f"conversation-{conv_id}.archive.json"
    backup_path = storage / f"conversation-{conv_id}.archive.json.bak"
    archive_bytes = json.dumps(archived, ensure_ascii=False).encode()
    archive_path.write_bytes(archive_bytes)

    listed = call("GET", "/agent/archive")
    stats = listed.get("stats") or {}
    msgs = listed.get("messages") or []
    ok("GET /agent/archive 返回会话 id/条数/角色统计",
       listed.get("ok") is True and listed.get("conversationId") == conv_id
       and listed.get("count") == 3
       and stats.get("total") == 3 and stats.get("user") == 1
       and stats.get("assistant") == 1 and stats.get("tool") == 1
       and stats.get("oldest", 0) < stats.get("newest", 0),
       (listed.get("ok"), listed.get("conversationId"), listed.get("count"), stats))
    ok("归档消息按时间线返回并带预览/推理/工具字段",
       len(msgs) == 3
       and [m.get("id") for m in msgs] == [arc_user, arc_asst, arc_tool]
       and "ALPHA_TOKEN" in str(msgs[0].get("preview"))
       and "reasoning-token" in str(msgs[1].get("reasoningPreview"))
       and msgs[1].get("toolName") is None
       and msgs[1].get("toolCalls") == ["readFile"]
       and msgs[2].get("toolName") == "readFile",
       msgs)

    searched = call("GET", "/agent/archive?q=ALPHA_TOKEN")
    ok("搜索命中正文/推理（大小写不敏感）",
       searched.get("ok") is True and searched.get("matched") == 2
       and [m.get("id") for m in searched.get("messages") or []] ==
           [arc_user, arc_asst],
       (searched.get("matched"), searched.get("messages")))
    searched = call("GET", "/agent/archive?q=REASONING-TOKEN")
    ok("搜索命中推理字段",
       searched.get("ok") is True and searched.get("matched") == 1
       and (searched.get("messages") or [{}])[0].get("id") == arc_asst,
       searched.get("messages"))
    searched = call("GET", "/agent/archive?q=archived-notes.md")
    ok("搜索命中工具调用参数",
       searched.get("ok") is True and searched.get("matched") == 1
       and (searched.get("messages") or [{}])[0].get("id") == arc_asst,
       searched.get("messages"))

    long_row = next((m for m in msgs if m.get("id") == arc_tool), {})
    ok("桥预览截断到 200 字符内并标记 truncated",
       len(str(long_row.get("preview", ""))) <= 200
       and str(long_row.get("preview", "")).endswith("…")
       and long_row.get("previewTruncated") is True
       and int(long_row.get("chars", 0)) > 200,
       long_row)

    unknown = call("POST", "/agent/archive/restore", {"window": str(uuid.uuid4()).upper()})
    ok("未知窗口 id 返回 error",
       unknown.get("ok") is False and bool(unknown.get("error")), unknown)

    # 无活动会话：/agent/new 清空当前会话，archive 端点报 no active conversation
    call("POST", "/agent/new", {})
    empty = call("GET", "/agent/archive")
    empty_restore = call("POST", "/agent/archive/restore", {})
    ok("无活动会话时 GET/restore 返回 error",
       empty.get("ok") is False and bool(empty.get("error"))
       and empty_restore.get("ok") is False and bool(empty_restore.get("error")),
       (empty, empty_restore))
    reopened = call("POST", "/agent/open", {"conversationId": conv_id})
    time.sleep(0.5)
    again = call("GET", "/agent/archive")
    ok("重新打开会话后归档仍在",
       reopened.get("ok") is not False and again.get("ok") is True
       and again.get("count") == 3,
       (reopened, again.get("ok"), again.get("count")))

    restored = call("POST", "/agent/archive/restore", {})
    ok("POST /agent/archive/restore 合并成功并删除归档",
       restored.get("ok") is True and restored.get("restoredCount") == 2
       and restored.get("archiveRemoved") is True
       and restored.get("messages") == 4
       and not archive_path.exists(),
       restored)
    ok("恢复前写入 .archive.json.bak 且备份字节等于原归档",
       backup_path.is_file() and sha(backup_path) == hashlib.sha256(archive_bytes).hexdigest(),
       f"backup={backup_path} exists={backup_path.is_file()}")
    live_now = call("GET", "/agent/messages")
    now_msgs = live_now.get("messages") or []
    now_ids = [m.get("id") for m in now_msgs]
    ok("恢复后当前消息归档在前、live 余项在后、同 id 不翻倍",
       now_ids == [arc_user, arc_asst, arc_tool, live2]
       and len(set(now_ids)) == 4
       and now_msgs[0].get("content") == "Archived question about ALPHA_TOKEN"
       and now_msgs[-1].get("content") == "Live answer",
       [(m.get("id"), m.get("role"), str(m.get("content"))[:40]) for m in now_msgs])
    after = call("GET", "/agent/archive")
    ok("恢复后归档列表为空",
       after.get("ok") is True and after.get("count") == 0
       and after.get("messages") == [], after)

    second = call("POST", "/agent/archive/restore", {})
    ok("再次 restore 报无归档且不重复",
       second.get("ok") is False and bool(second.get("error"))
       and len((call("GET", "/agent/messages").get("messages") or [])) == 4,
       second)

    # 清空路径：写第二份归档（2 条）→ clear 留备份并清空
    clear_archived = [
        msg(str(uuid.uuid4()).upper(), "user", "Clear-me user turn", 8),
        msg(str(uuid.uuid4()).upper(), "assistant", "Clear-me assistant turn", 4),
    ]
    clear_bytes = json.dumps(clear_archived, ensure_ascii=False).encode()
    archive_path.write_bytes(clear_bytes)
    cleared = call("POST", "/agent/archive/clear", {})
    ok("POST /agent/archive/clear 清空归档并保留备份",
       cleared.get("ok") is True and cleared.get("clearedCount") == 2
       and cleared.get("archiveRemoved") is True
       and not archive_path.exists()
       and backup_path.is_file() and sha(backup_path) == hashlib.sha256(clear_bytes).hexdigest(),
       cleared)
    after_clear = call("GET", "/agent/archive")
    ok("清空后归档为空且当前会话消息不变",
       after_clear.get("ok") is True and after_clear.get("count") == 0
       and len((call("GET", "/agent/messages").get("messages") or [])) == 4,
       after_clear)

    shot = call("GET", "/panel/snapshot?name=agentarchive", timeout=60)
    shot_path = pathlib.Path(shot.get("path") or "")
    ok("agentarchive 离屏快照拍得出来（夹具 4 条消息）",
       shot_path.is_file() and shot_path.stat().st_size > 1000
       and (shot.get("messages") or 0) >= 4,
       json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))

    # 清理本次导入的会话与归档文件（按脚本记录的 id）
    try:
        call("POST", "/conversations/delete", {"id": conv_id})
    except Exception:
        pass
    for suffix in (".json", ".json.bak", ".archive.json", ".archive.json.bak"):
        try:
            (storage / f"conversation-{conv_id}{suffix}").unlink()
        except FileNotFoundError:
            pass

    failed = [label for label, good in checks if not good]
    print(f"\n会话归档浏览与恢复 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
