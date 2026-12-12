#!/usr/bin/env python3
"""会话级模型钉选 E2E（v0.9.20 H0，补 v0.9.19 ②-2 的定向区）。

只走桥、不请求模型：创建临时档案 → `bind-model` 钉到当前会话 → `/model` 回读 →
落盘断言（只写当前会话这一个文件）→ 删除档案 → 回落全局 → 清除钉选。

用法：python3 tests/model-pin-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import json
import os
import pathlib
import sys
import time
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def last_assistant():
    rows = call("GET", "/agent/messages").get("messages") or []
    for row in reversed(rows):
        if row.get("role") == "assistant":
            return row.get("content") or ""
    return ""


def send_model_command():
    before = last_assistant()
    call("POST", "/agent/send", {"text": "/model"})
    deadline = time.time() + 15
    while time.time() < deadline:
        text = last_assistant()
        if text and text != before:
            return text
        time.sleep(0.25)
    return ""


def conversation_file(storage, conv_id):
    return os.path.join(storage, f"conversation-{conv_id}.json")


def wait_saved(storage, conv_id, needle, timeout=12):
    path = conversation_file(storage, conv_id)
    deadline = time.time() + timeout
    saved = ""
    while time.time() < deadline:
        if os.path.exists(path):
            saved = open(path, encoding="utf-8", errors="ignore").read()
            if needle in saved:
                return saved
        time.sleep(0.3)
    return saved


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    data_dir = (state.get("startup") or {}).get("dataDir") or ""
    storage = os.path.join(data_dir, "storage")
    if not os.path.isdir(storage):
        print(f"✗ storage 不可用：{storage}")
        return 2

    name = f"pin-e2e-{uuid.uuid4().hex[:6]}"
    created = call("POST", "/ai/profiles", {
        "name": name,
        "endpoint": "http://127.0.0.1:65531/v1/chat/completions",
        "model": "pin-e2e-model",
        "key": "sk-pin-e2e-000000000000",
    })
    pin = created.get("id")
    ok("临时档案创建", bool(pin), str(created)[:200])
    if not pin:
        return 1

    try:
        bound = call("POST", "/agent/roster", {"action": "bind-model", "profile": pin})
        ok("bind-model 钉到当前会话", bound.get("ok") is True and name in (bound.get("model") or ""),
           str(bound)[:200])

        reply = send_model_command()
        ok("/model 回读钉选档案", name in reply, reply[:200])

        conv_id = (call("GET", "/agent/trace") or {}).get("conversation") or ""
        saved = wait_saved(storage, conv_id, pin)
        ok("钉选落到当前会话文件", pin in saved, f"conversation-{conv_id}.json")
        others = []
        for entry in os.listdir(storage):
            if not entry.startswith("conversation-") or not entry.endswith(".json"):
                continue
            if entry == f"conversation-{conv_id}.json":
                continue
            try:
                if pin in open(os.path.join(storage, entry), encoding="utf-8",
                               errors="ignore").read():
                    others.append(entry)
            except OSError:
                continue
        ok("其它会话不受影响", not others, str(others[:3]))

        # 删除钉选档案：钉选目标不存在 → 回落全局档案（回读里不再出现钉选名）
        call("POST", "/ai/profiles/delete", {"id": pin})
        reply = send_model_command()
        ok("删档案后回落全局", reply != "" and name not in reply, reply[:200])

        # 清除钉选：会话文件里不再带这个 id
        call("POST", "/agent/roster", {"action": "bind-model"})
        deadline = time.time() + 12
        cleared = False
        while time.time() < deadline:
            path = conversation_file(storage, conv_id)
            if os.path.exists(path) and pin not in open(path, encoding="utf-8",
                                                       errors="ignore").read():
                cleared = True
                break
            time.sleep(0.3)
        ok("清除后会话文件无钉选", cleared)
    finally:
        try:
            call("POST", "/ai/profiles/delete", {"id": pin})
        except Exception:
            pass

    failed = [label for label, cond in checks if not cond]
    print(f"\n会话级模型钉选：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print(f"  ✗ {label}")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
