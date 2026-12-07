#!/usr/bin/env python3
"""JobWatch 忙碌不预占 resume E2E（v0.9.2 件 7）。

场景：被监视的命令在 Agent 回合进行中失败 → 不能消耗唯一一次 resume；
回合结束后由 15s 检测链补发汇报回合。
前置：封闭实例；脚本自起 8880 延迟假端点并还原档案、删除自建会话。
用法：python3 tests/jobwatch-busy-e2e.py
"""

import json
import os
import sys
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

BASE = os.environ.get("DESIRE_BASE", "http://127.0.0.1:8799")
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(path, payload=None, timeout=30):
    data = json.dumps(payload).encode() if payload is not None else None
    req = urllib.request.Request(BASE + path, data=data,
                                 headers={"Content-Type": "application/json"})
    with opener.open(req, timeout=timeout) as resp:
        return json.load(resp)


class SlowLLM(BaseHTTPRequestHandler):
    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        if length:
            self.rfile.read(length)
        time.sleep(10)   # 让回合稳定处于 busy，覆盖命令终态
        base = {"id": "chatcmpl-busy", "object": "chat.completion.chunk",
                "created": int(time.time()), "model": "busy-fake"}
        chunks = [
            dict(base, choices=[{"index": 0, "delta": {"role": "assistant",
                                                       "content": "done"}, "finish_reason": None}]),
            dict(base, choices=[{"index": 0, "delta": {}, "finish_reason": "stop"}]),
            dict(base, choices=[], usage={"prompt_tokens": 10, "completion_tokens": 5}),
        ]
        try:
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.end_headers()
            for chunk in chunks:
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush()
        except Exception:
            pass
        self.close_connection = True

    def log_message(self, *args):
        pass


def watch_row(watch_id):
    for row in call("/jobs/watches").get("watches", []):
        if row.get("id") == watch_id:
            return row
    return None


def job_state(job_id):
    for job in call("/jobs").get("jobs", []):
        if job.get("id") == job_id:
            return job.get("state")
    return None


def main() -> int:
    state = call("/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated":
        print("✗ 需要封闭实例（--dataDir）")
        return 2

    server = ThreadingHTTPServer(("127.0.0.1", 8880), SlowLLM)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    original = None
    conv_id = None
    job_id = None
    try:
        profiles = call("/ai/profiles")
        target = next((p for p in profiles["profiles"] if p.get("active")), None)
        ok("有活动模型档案", target is not None)
        if target:
            original = dict(target)
            call("/ai/profiles", {
                "id": target["id"], "name": target["name"],
                "endpoint": "http://127.0.0.1:8880/v1/chat/completions",
                "model": "busy-fake", "models": target.get("models") or [],
                "headers": target.get("headers") or {},
                "apiFormat": target.get("apiFormat"),
                "key": "busy-e2e-key-1234567890",
            })

        call("/agent/new", {})
        # 新会话要有一回合才落到 trace/会话文件；先用同一假端点热身。
        call("/agent/send", {"text": "WARMUP"})
        deadline = time.time() + 40
        while time.time() < deadline:
            if not call("/agent/messages").get("busy"):
                break
            time.sleep(0.5)
        conv_id = call("/agent/trace").get("conversation")
        ok("已建测试会话", bool(conv_id), conv_id)

        # 后台命令 6s 后失败；watch 的 resume 回合应等到 agent 空闲。
        run = call("/jobs/run", {
            "tool": "python3",
            "args": ["-c", "import time;time.sleep(6);raise SystemExit(3)"],
            "title": "busy-watch", "report": "none",
            "timeoutMinutes": 1, "conversationId": conv_id,
        })
        job_id = run.get("jobID") or ""
        ok("命令已启动", bool(job_id), run)
        watched = call("/jobs/watch", {
            "ids": [job_id], "mode": "resume", "conversationId": conv_id,
        })
        watch_id = watched.get("watchId") or ""
        ok("watch 已建立", bool(watch_id), watched)

        call("/agent/send", {"text": "BUSY-HOLD"})
        time.sleep(1.0)
        busy = call("/state").get("agentBusy") or call("/agent/messages").get("busy")
        ok("回合进行中", bool(busy), busy)

        # 等命令进入终态（此时回合仍在跑 10s 延迟）。
        for _ in range(40):
            if job_state(job_id) in ("failed", "done"):
                break
            time.sleep(0.3)
        ok("命令已失败（回合仍忙）", job_state(job_id) == "failed", job_state(job_id))
        row = watch_row(watch_id)
        ok("忙碌时未预占 resumeUsed", row is not None and row.get("resumeUsed") is False, row)

        # 等回合结束 + 15s 检测链补发。提示词按应用语言本地化，别断言英文；
        # 判据 = 出现一条新的 user 消息（汇报回合的注入 prompt）。
        before_ids = {m.get("id") for m in call("/agent/messages").get("messages", [])}
        sent = None
        for _ in range(80):
            time.sleep(0.5)
            row = watch_row(watch_id)
            messages = call("/agent/messages").get("messages", [])
            fresh_user = [m for m in messages
                          if m.get("id") not in before_ids and m.get("role") == "user"]
            if row is not None and row.get("resumeUsed") is True and fresh_user:
                sent = True
                break
        ok("空闲后补发汇报回合", sent is True)
        row = watch_row(watch_id)
        ok("补发后 resumeUsed 置位", row is not None and row.get("resumeUsed") is True, row)
    finally:
        if job_id:
            try:
                call("/jobs/action", {"action": "delete", "id": job_id})
            except Exception:
                pass
        if original:
            try:
                call("/ai/profiles", {
                    "id": original["id"], "name": original["name"],
                    "endpoint": original["endpoint"], "model": original["model"],
                    "models": original.get("models") or [],
                    "headers": original.get("headers") or {},
                    "apiFormat": original.get("apiFormat"),
                })
            except Exception:
                pass
        if conv_id:
            try:
                call("/conversations/delete", {"ids": [conv_id]})
            except Exception:
                pass
        server.shutdown()
        server.server_close()

    failed = [name for name, good in checks if not good]
    print(f"\nJobWatch 忙碌恢复 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    if failed:
        for name in failed:
            print("  -", name)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
