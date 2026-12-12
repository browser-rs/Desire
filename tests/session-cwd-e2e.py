#!/usr/bin/env python3
"""会话工作目录 E2E（v0.9.20 ②-2）。

`/cwd <path>` 或桥 `POST /agent/cwd` 设置会话级目录；`runCommand` 的默认 cwd
随之切换（未设置 = Agent 工作区）；无效路径拒绝且不改现状；清除后回到工作区；
设置随会话文件落盘。

用法：python3 tests/session-cwd-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import json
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


def call(method, path, body=None, timeout=180):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def run_cwd():
    """runCommand 里用 python3 打印 cwd（python3 在允许清单里）。"""
    result = call("POST", "/diag/tool-chain", {"steps": [{
        "tool": "runCommand",
        "args": {"tool": "python3", "args": ["-c", "import os;print(os.getcwd())"]},
    }]})
    return result.get("text") or ""


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    workspace = pathlib.Path(state.get("agentWorkspace") or "")
    if not workspace.is_dir():
        print(f"✗ agentWorkspace 不可用：{workspace}")
        return 2
    folder = workspace / f"cwd-e2e-{uuid.uuid4().hex[:6]}"
    folder.mkdir(parents=True, exist_ok=True)
    try:
        initial = call("GET", "/agent/cwd")
        ok("初始为 Agent 工作区", initial.get("path") in (None, "") and
           initial.get("effective") == str(workspace), str(initial)[:200])

        set_result = call("POST", "/agent/cwd", {"path": str(folder)})
        ok("设置会话目录", set_result.get("ok") is True and set_result.get("path") == str(folder),
           str(set_result)[:200])
        readback = call("GET", "/agent/cwd")
        ok("回读会话目录", readback.get("path") == str(folder), str(readback)[:200])

        command_text = run_cwd()
        ok("runCommand 落在会话目录", str(folder) in command_text, command_text[:240])

        bad = call("POST", "/agent/cwd", {"path": "/nonexistent-cwd-xyz"})
        ok("无效路径被拒绝", bool(bad.get("error")), str(bad)[:200])
        ok("拒绝后目录不变", (call("GET", "/agent/cwd") or {}).get("path") == str(folder))

        # 落盘：会话文件里带 workingDirectory（保存有防抖，轮询）
        conv_id = (call("GET", "/agent/trace") or {}).get("conversation") or ""
        saved_path = pathlib.Path((state.get("startup") or {}).get("dataDir") or "") \
            / "storage" / f"conversation-{conv_id}.json"
        deadline = time.time() + 12
        saved = False
        while time.time() < deadline:
            if saved_path.exists():
                try:
                    data = json.loads(saved_path.read_text(encoding="utf-8"))
                except (OSError, json.JSONDecodeError):
                    data = {}
                if data.get("workingDirectory") == str(folder):
                    saved = True
                    break
            time.sleep(0.3)
        ok("会话文件记下工作目录", saved, str(saved_path))

        cleared = call("POST", "/agent/cwd", {})
        ok("清除会话目录", cleared.get("ok") is True and cleared.get("path") is None,
           str(cleared)[:200])
        back = run_cwd()
        ok("清除后 runCommand 回到工作区", str(workspace) in back, back[:240])

        # slash：/cwd <path> 与 /cwd off
        call("POST", "/agent/send", {"text": f"/cwd {folder}"})
        time.sleep(1.2)
        rows = call("GET", "/agent/messages").get("messages") or []
        assistant = next((m.get("content") or "" for m in reversed(rows)
                          if m.get("role") == "assistant"), "")
        ok("slash /cwd 生效", str(folder) in assistant, assistant[:200])
        call("POST", "/agent/send", {"text": "/cwd off"})
        time.sleep(1.2)
        ok("slash /cwd off 清除", (call("GET", "/agent/cwd") or {}).get("path") is None)
    finally:
        try:
            folder.rmdir()
        except OSError:
            pass

    failed = [label for label, passed in checks if not passed]
    print(f"\n会话工作目录 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
