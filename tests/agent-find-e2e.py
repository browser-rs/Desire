#!/usr/bin/env python3
"""会话查找 2.0 E2E（v0.9.24 ②-2）：导入含思考/工具参数/工具结果/引用/正文的
会话夹具 → `/agent/find` 按字段命中并返回 snippet（每消息一条、优先级正确）。

用法：python3 tests/agent-find-e2e.py
前置：封闭实例（run-targeted 起）。
"""
import json
import pathlib
import sys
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


def main() -> int:
    guard_single_dev_instance()
    ids = {k: str(uuid.uuid4()) for k in ("u", "a", "tool", "qu")}
    created = 700_100_000
    payload = {
        "format": "desire-conversation/1",
        "exportedAt": created + 10,
        "title": "find fixture",
        "model": "fake-find",
        "messages": [
            {"id": ids["u"], "role": "user", "content": "正文 FIND-CONTENT", "createdAt": created},
            {"id": ids["a"], "role": "assistant", "content": "answer",
             "reasoning": "思考 FIND-THINK", "createdAt": created + 1,
             "toolCalls": [{"id": "call-find-1", "type": "function",
                            "function": {"name": "readFile",
                                         "arguments": "{\"path\":\"FIND-ARG.txt\"}"}}]},
            {"id": ids["tool"], "role": "tool", "content": "结果 FIND-RESULT",
             "toolCallId": "call-find-1", "toolName": "readFile", "createdAt": created + 2},
            {"id": ids["qu"], "role": "user", "content": "再问",
             "quoted": {"messageID": ids["a"], "role": "assistant",
                        "excerpt": "引用 FIND-QUOTE", "createdAt": created + 3},
             "createdAt": created + 4},
        ],
    }
    new_id = ""
    call("POST", "/agent/new")
    try:
        imported = call("POST", "/agent/conversations/import",
                        {"json": json.dumps(payload, ensure_ascii=False)})
        new_id = imported.get("id") or ""
        ok("导入夹具会话", imported.get("ok") is True and bool(new_id), imported)

        def find(q):
            return call("GET", "/agent/find?q=" + urllib.parse.quote(q))

        content = find("FIND-CONTENT")
        ok("正文命中 field=content 且带 snippet",
           content.get("count") == 1 and content.get("hits")
           and content["hits"][0].get("field") == "content"
           and "FIND-CONTENT" in content["hits"][0].get("snippet", ""), content)
        think = find("FIND-THINK")
        ok("思考命中 field=reasoning",
           think.get("count") == 1 and think["hits"][0].get("field") == "reasoning"
           and "FIND-THINK" in think["hits"][0].get("snippet", ""), think)
        arg = find("FIND-ARG")
        ok("工具参数命中 field=toolCall",
           arg.get("count") == 1 and arg["hits"][0].get("field") == "toolCall"
           and "FIND-ARG" in arg["hits"][0].get("snippet", ""), arg)
        result = find("FIND-RESULT")
        ok("工具结果命中 field=toolResult",
           result.get("count") == 1 and result["hits"][0].get("field") == "toolResult"
           and "FIND-RESULT" in result["hits"][0].get("snippet", ""), result)
        quote = find("FIND-QUOTE")
        ok("引用命中 field=quoted",
           quote.get("count") == 1 and quote["hits"][0].get("field") == "quoted"
           and "FIND-QUOTE" in quote["hits"][0].get("snippet", ""), quote)
        all_hits = find("FIND")
        ok("宽查询每消息一条、字段优先级正确（正文/结果 → 思考 → 引用 → 工具）",
           all_hits.get("count") == 4
           and [h.get("field") for h in all_hits.get("hits", [])]
               == ["content", "reasoning", "toolResult", "quoted"],
           all_hits.get("hits"))
        missing = find("NO-SUCH-FIND-TOKEN")
        ok("无命中为空", missing.get("count") == 0 and not missing.get("hits"), missing)
    finally:
        if new_id:
            try:
                call("POST", "/conversations/delete", {"ids": [new_id]})
            except Exception:
                pass
    failed = [label for label, good in checks if not good]
    print(f"\n会话查找 2.0 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
