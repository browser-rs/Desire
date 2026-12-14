#!/usr/bin/env python3
r"""会话 JSON 导出 / 导入 E2E（v0.9.23 ②-2）。

不调用模型：直接造一份 `desire-conversation/1` 夹具（消息/工具调用与结果/引用/
候选/用量），经桥导入 → 直播会话看到这些消息 → 再导出并逐字段核对：
- 消息 id / 工具调用 id / 引用目标 / 候选 key 全部重映射；
- 工具调用与结果仍按 id 配对；
- 候选正文、标题、模型保留；
- 导出的文件再导入一次 = 又一份新会话（同一文件导两次不串）。
另外：未来格式 / 空消息 / 坏 JSON 都被拒，且不产生新会话。

前置：封闭实例（run-targeted 起）。
用法：python3 tests/agent-json-e2e.py（bash tests/run-targeted.sh agent-json）
"""

import json
import pathlib
import sys
import time
import urllib.parse
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def conversations_count():
    return len(call("GET", "/conversations?limit=50").get("conversations") or [])


def destroyed(ids):
    if not ids:
        return
    try:
        call("POST", "/conversations/delete", {"ids": ids})
    except Exception:
        pass


def fixture():
    """五条消息：user → assistant（工具调用 + 用量）→ tool 结果 → user（引用）→
    assistant；候选挂最后一条 user 上。id 用随机 UUID，便于断言"全部换新"。"""
    ids = {name: str(uuid.uuid4()) for name in
           ("user1", "assistant1", "tool", "user2", "assistant2", "variantA", "variantB")}
    created = 700_000_000
    messages = [
        {"id": ids["user1"], "role": "user", "content": "JSON import hello",
         "createdAt": created},
        {"id": ids["assistant1"], "role": "assistant", "content": "answer A",
         "createdAt": created + 1, "model": "fake-json",
         "promptTokens": 11, "completionTokens": 5,
         "toolCalls": [{"id": "call-json-1", "type": "function",
                        "function": {"name": "readFile",
                                     "arguments": "{\"path\":\"a.txt\"}"}}]},
        {"id": ids["tool"], "role": "tool", "content": "file body",
         "toolCallId": "call-json-1", "toolName": "readFile",
         "createdAt": created + 2},
        {"id": ids["user2"], "role": "user", "content": "JSON import second",
         "createdAt": created + 3,
         "quoted": {"messageID": ids["assistant1"], "role": "assistant",
                    "excerpt": "answer A", "createdAt": created + 4}},
        {"id": ids["assistant2"], "role": "assistant", "content": "answer B",
         "createdAt": created + 5, "feedback": "up", "model": "fake-json"},
    ]
    payload = {
        "format": "desire-conversation/1",
        "exportedAt": 700_000_010,
        "title": "JSON import fixture",
        "model": "fake-json",
        "messages": messages,
        "answerVariants": {
            ids["user2"]: [
                {"id": ids["variantA"], "content": "answer B", "createdAt": created + 6},
                {"id": ids["variantB"], "content": "answer B v2", "createdAt": created + 7},
            ]
        },
    }
    return payload, ids


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2

    created_ids = []
    try:
        payload, old = fixture()
        # /agent/new：让导入切过去的会话就是当前实时会话，消息端点才看得到。
        call("POST", "/agent/new")
        before = conversations_count()
        imported = call("POST", "/agent/conversations/import",
                        {"json": json.dumps(payload, ensure_ascii=False)})
        new_id = imported.get("id") or ""
        if new_id:
            created_ids.append(new_id)
        ok("导入返回新会话 id", imported.get("ok") is True and bool(new_id), imported)
        ok("会话数 +1（没有覆盖既有会话）", conversations_count() == before + 1,
           f"{before} -> {conversations_count()}")

        msgs = call("GET", "/agent/messages").get("messages") or []
        contents = [m.get("content") or "" for m in msgs]
        ok("实时会话已是导入的消息",
           len(msgs) == 5 and "JSON import hello" in contents
           and "answer B" in contents, contents)
        user2 = next((m for m in msgs if m.get("content") == "JSON import second"), {})
        ok("引用摘要保留", (user2.get("quoted") or {}).get("excerpt") == "answer A",
           user2.get("quoted"))
        assistant1 = next((m for m in msgs if m.get("content") == "answer A"), {})
        ok("工具调用保留（名字）", assistant1.get("toolCalls") == ["readFile"],
           assistant1.get("toolCalls"))
        ok("用量保留", assistant1.get("promptTokens") == 11
           and assistant1.get("completionTokens") == 5, assistant1)
        ok("评价保留",
           any(m.get("feedback") == "up" for m in msgs),
           [m.get("feedback") for m in msgs])

        variants = call("GET", "/agent/variants")
        ok("候选跟着导入（2 版）", variants.get("count") == 2
           and {v.get("content") for v in (variants.get("variants") or [])}
           == {"answer B", "answer B v2"}, variants)

        exported = call("GET", f"/agent/conversations/json?id={new_id}")
        ok("导出成功", exported.get("ok") is True and exported.get("json"), exported.keys())
        doc = json.loads(exported.get("json") or "{}")
        new_ids = [m.get("id") for m in (doc.get("messages") or [])]
        ok("导出格式与标题", doc.get("format") == "desire-conversation/1"
           and doc.get("title") == "JSON import fixture"
           and doc.get("model") == "fake-json", {k: doc.get(k) for k in ("format", "title", "model")})
        ok("导出 5 条消息", len(new_ids) == 5, new_ids)
        ok("消息 id 全部换新",
           bool(new_ids) and set(new_ids).isdisjoint(set(old.values())), new_ids)

        new_assistant1 = (doc.get("messages") or [{}])[1]
        new_tool = (doc.get("messages") or [{}, {}, {}])[2]
        call_id = ((new_assistant1.get("toolCalls") or [{}])[0] or {}).get("id")
        ok("工具调用与结果仍配对",
           bool(call_id) and new_tool.get("toolCallId") == call_id,
           (call_id, new_tool.get("toolCallId")))
        new_user2 = (doc.get("messages") or [{}, {}, {}, {}])[3]
        ok("引用目标映射到新 assistant id",
           (new_user2.get("quoted") or {}).get("messageID") == new_assistant1.get("id"),
           (new_user2.get("quoted") or {}).get("messageID"))
        groups = doc.get("answerVariants") or {}
        ok("候选 key 映射到新 user id",
           list(groups.keys()) == [new_user2.get("id")], list(groups.keys()))
        group = next(iter(groups.values()), [])
        ok("候选正文保留且 id 换新",
           {v.get("content") for v in group} == {"answer B", "answer B v2"}
           and all(v.get("id") not in (old["variantA"], old["variantB"]) for v in group),
           group)

        # 同一份导出再导入：又一份新会话，内容一致（id 不同）。
        again = call("POST", "/agent/conversations/import", {"json": exported.get("json")})
        second_id = again.get("id") or ""
        if second_id:
            created_ids.append(second_id)
        ok("同一文件再导入 = 另一份新会话",
           again.get("ok") is True and second_id and second_id != new_id, again)
        second_msgs = call("GET", "/agent/messages").get("messages") or []
        ok("再导入内容一致",
           [m.get("content") or "" for m in second_msgs]
           == [m.get("content") or "" for m in msgs],
           [m.get("content") for m in second_msgs])

        # 拒收面：格式 / 空会话 / 坏 JSON——都不产生新会话。
        guard = conversations_count()
        bad_format = call("POST", "/agent/conversations/import", {
            "json": json.dumps({"format": "desire-conversation/9", "title": "x",
                                "exportedAt": 0,
                                "messages": [{"id": str(uuid.uuid4()), "role": "user",
                                              "content": "x", "createdAt": 0}]})})
        ok("未来格式被拒", bool(bad_format.get("error")), bad_format)
        empty = call("POST", "/agent/conversations/import", {
            "json": json.dumps({"format": "desire-conversation/1", "title": "empty",
                                "exportedAt": 0, "messages": []})})
        ok("空会话被拒", bool(empty.get("error")), empty)
        corrupt = call("POST", "/agent/conversations/import", {"json": "not json"})
        ok("坏 JSON 被拒", bool(corrupt.get("error")), corrupt)
        ok("拒收不产生会话", conversations_count() == guard,
           f"{guard} -> {conversations_count()}")
    finally:
        try:
            call("POST", "/agent/new")
        except Exception:
            pass
        destroyed(created_ids)

    failed = [label for label, good in checks if not good]
    print(f"\n会话 JSON 导出/导入 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  -", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
