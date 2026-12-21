#!/usr/bin/env python3
"""会话 fork 谱系与分支导航 E2E（v0.9.46 A-18）。

覆盖：forkOrigin 持久化、分支消息复制/标题/系统说明、父/兄弟/路径/深度/子计数、
删父 parentMissing、非法/未知输入、源会话不变、快照 conversationforklineage；
全程仅操作测试导入并清理的会话。不占前台、不联网。
用法：python3 tests/conversation-fork-lineage-e2e.py（run-targeted conversation-fork-lineage）
前置：封闭实例（run-targeted 起）。
"""
import json
import pathlib
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:600]}"), flush=True)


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


def export_doc(cid):
    res = call("GET", f"/agent/conversations/json?id={cid}")
    raw = res.get("json") or "{}"
    try:
        return json.loads(raw)
    except Exception:
        return {}


def import_fixture(tag):
    mids = [str(uuid.uuid4()) for _ in range(3)]
    base = 730_000_000
    payload = {
        "format": "desire-conversation/1",
        "exportedAt": base + 100,
        "title": f"Fork Source {tag}",
        "model": "fake-fork",
        "messages": [
            {"id": mids[0], "role": "user", "content": f"FORK-USER-ONE-{tag}",
             "createdAt": base},
            {"id": mids[1], "role": "assistant", "content": f"FORK-ANSWER-ONE-{tag}",
             "createdAt": base + 1},
            {"id": mids[2], "role": "user", "content": f"FORK-USER-TWO-{tag}",
             "createdAt": base + 2},
        ],
    }
    imported = call("POST", "/agent/conversations/import",
                    {"json": json.dumps(payload, ensure_ascii=False)})
    return imported, mids


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    tag = uuid.uuid4().hex[:6]
    created = []
    source_id = ""
    try:
        call("POST", "/agent/new")
        imported, mids = import_fixture(tag)
        source_id = imported.get("id") or ""
        if source_id:
            created.append(source_id)
        ok("夹具会话导入", imported.get("ok") is True and bool(source_id), imported)
        if not source_id:
            return 1
        source_doc = export_doc(source_id)
        source_messages = source_doc.get("messages") or []
        ok("源会话三条消息", len(source_messages) == 3, source_doc.get("title"))
        # 导入会重映射消息 id：后续 fork 必须使用导入后的会话消息 id。
        if len(source_messages) == 3:
            mids = [m.get("id") for m in source_messages]

        bad = call("POST", "/conversations/fork", {"conversationID": "bad", "messageID": mids[0]})
        ok("非法 UUID -> invalid-input", bad.get("ok") is False and bad.get("code") == "invalid-input", bad)
        missing_conv = call("POST", "/conversations/fork",
                            {"conversationID": str(uuid.uuid4()), "messageID": mids[0]})
        ok("未知会话 -> not-found",
           missing_conv.get("ok") is False and missing_conv.get("code") == "not-found", missing_conv)
        bad_msg = call("POST", "/conversations/fork",
                       {"conversationID": source_id, "messageID": str(uuid.uuid4())})
        ok("未知消息 -> message-not-found",
           bad_msg.get("ok") is False and bad_msg.get("code") == "message-not-found", bad_msg)

        fork1 = call("POST", "/conversations/fork",
                     {"conversationID": source_id, "messageID": mids[1]})
        fork1_id = fork1.get("id") or ""
        if fork1_id:
            created.append(fork1_id)
        ok("fork 成功并返回来源/标题",
           fork1.get("ok") is True and bool(fork1_id) and fork1_id != source_id
           and fork1.get("parentConversationID") == source_id
           and fork1.get("parentMessageID") == mids[1]
           and (source_doc.get("title") or "") in str(fork1.get("title") or "")
           and fork1.get("title") != source_doc.get("title"),
           fork1)
        if not fork1_id:
            return 1
        doc1 = export_doc(fork1_id)
        msgs1 = doc1.get("messages") or []
        ok("fork 复制到指定消息 + 系统说明",
           len(msgs1) == 3
           and (msgs1[0].get("content") or "").startswith(f"FORK-USER-ONE-{tag}")
           and (msgs1[1].get("content") or "").startswith(f"FORK-ANSWER-ONE-{tag}")
           and msgs1[2].get("role") == "system"
           and (source_doc.get("title") or "") in (msgs1[2].get("content") or ""),
           msgs1)
        listing = call("GET", "/conversations?limit=100").get("conversations") or []
        row1 = next((r for r in listing if r.get("id") == fork1_id), {})
        ok("会话列表带 forkParentID/forkOriginMessageID",
           row1.get("forkParentID") == source_id
           and row1.get("forkOriginMessageID") == mids[1], row1)
        source_doc2 = export_doc(source_id)
        ok("源会话未被修改",
           source_doc2.get("title") == source_doc.get("title")
           and len(source_doc2.get("messages") or []) == 3)

        lin_src = call("GET", f"/conversations/lineage?id={source_id}")
        ok("源会话谱系：非分支、无父、路径自身",
           lin_src.get("ok") is True and lin_src.get("isFork") is False
           and lin_src.get("parent") is None and lin_src.get("parentMissing") is False
           and lin_src.get("rootID") == source_id and lin_src.get("depth") == 0
           and lin_src.get("path") == [source_id]
           and lin_src.get("childrenCount") == 1, lin_src)
        lin1 = call("GET", f"/conversations/lineage?id={fork1_id}")
        parent = lin1.get("parent") or {}
        ok("分支谱系：父/根/深度/路径/分支序号",
           lin1.get("ok") is True and lin1.get("isFork") is True
           and isinstance(parent, dict) and parent.get("id") == source_id
           and parent.get("available") is True
           and lin1.get("rootID") == source_id and lin1.get("depth") == 1
           and lin1.get("path") == [fork1_id, source_id]
           and lin1.get("siblingIndex") == 0 and lin1.get("siblingCount") == 1
           and lin1.get("hasCycle") is False and lin1.get("truncated") is False
           and isinstance(lin1.get("forkOrigin"), dict)
           and lin1.get("forkOrigin", {}).get("parentConversationID") == source_id
           and lin1.get("forkOrigin", {}).get("parentMessageID") == mids[1], lin1)
        ok("谱系错误：非法/未知",
           call("GET", "/conversations/lineage?id=bad").get("code") == "invalid-input"
           and call("GET", f"/conversations/lineage?id={uuid.uuid4()}").get("code") == "not-found")

        time.sleep(0.05)
        fork2 = call("POST", "/conversations/fork",
                     {"conversationID": source_id, "messageID": mids[2]})
        fork2_id = fork2.get("id") or ""
        if fork2_id:
            created.append(fork2_id)
        ok("第二个分支", fork2.get("ok") is True and bool(fork2_id), fork2)
        lin2 = call("GET", f"/conversations/lineage?id={fork2_id}")
        sibs = lin2.get("siblings") or []
        ok("兄弟分支计数与排序稳定",
           lin2.get("siblingCount") == 2 and lin2.get("siblingIndex") == 1
           and {s.get("id") for s in sibs} == {fork1_id, fork2_id}
           and sibs[0].get("id") == fork1_id and sibs[1].get("id") == fork2_id
           and sibs[0].get("isCurrent") is False and sibs[1].get("isCurrent") is True,
           lin2)
        source_children = call("GET", f"/conversations/lineage?id={source_id}")
        ok("源会话 childrenCount 随分支增加",
           source_children.get("childrenCount") == 2, source_children)

        time.sleep(0.05)
        grand = call("POST", "/conversations/fork",
                     {"conversationID": fork1_id, "messageID": msgs1[1].get("id")})
        grand_id = grand.get("id") or ""
        if grand_id:
            created.append(grand_id)
        lin_grand = call("GET", f"/conversations/lineage?id={grand_id}")
        ok("孙分支：深度 2、根为源、路径完整",
           lin_grand.get("ok") is True and lin_grand.get("depth") == 2
           and lin_grand.get("rootID") == source_id
           and lin_grand.get("path") == [grand_id, fork1_id, source_id]
           and (lin_grand.get("parent") or {}).get("id") == fork1_id, lin_grand)
        fork1_after = call("GET", f"/conversations/lineage?id={fork1_id}")
        ok("父分支 childrenCount=1",
           fork1_after.get("childrenCount") == 1, fork1_after)

        trashed = call("POST", "/conversations/trash", {"ids": [source_id]})
        ok("暂存源会话", trashed.get("ok") is True, trashed)
        orphan = call("GET", f"/conversations/lineage?id={fork1_id}")
        ok("父会话缺失：parentMissing=true、不崩",
           orphan.get("ok") is True and orphan.get("parentMissing") is True
           and orphan.get("parent") is None
           and orphan.get("rootID") == fork1_id and orphan.get("depth") == 0
           and orphan.get("path") == [fork1_id], orphan)
        call("POST", "/conversations/restore", {"ids": [source_id]})
        restored = call("GET", f"/conversations/lineage?id={fork1_id}")
        ok("恢复源会话后父链接恢复", (restored.get("parent") or {}).get("id") == source_id, restored)

        shot = call("GET", "/panel/snapshot?name=conversationforklineage", timeout=60)
        p = pathlib.Path(shot.get("path") or "")
        ok("快照 conversationforklineage PNG",
           p.is_file() and p.stat().st_size > 1000,
           {k: v for k, v in shot.items() if k != "path"})
    finally:
        try:
            call("POST", "/agent/new")
        except Exception:
            pass
        if created:
            try:
                call("POST", "/conversations/delete", {"ids": created})
            except Exception:
                pass
    failed = [label for label, value in checks if not value]
    print(f"\n会话 fork 谱系 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  -", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
