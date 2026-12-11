#!/usr/bin/env python3
"""常驻队列落盘与重启接管 E2E（v0.9.17 ④-1）。

覆盖：
  1) `/resident/queue/simulate` 入队 3 个回合 → `/resident/status` 显示 queued/顺序；
  2) SIGKILL 后重启：队列文件仍在，coordinator 按原优先级接管；
  3) 并发=1 时假模型收到的 prompt 顺序为 A→B→C，且同时最多 1 个请求；
  4) 队列清空、`maxConcurrent` 回显。

用法：python3 tests/resident-queue-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import glob
import http.server
import json
import os
import signal
import subprocess
import sys
import threading
import time
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from e2e_guard import guard_single_dev_instance, instance_data_dir, pids_with_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
MODEL_PORT = 8913
checks = []
state = {"order": [], "active": 0, "maxActive": 0}
lock = threading.Lock()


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


def sse(handler, events):
    body = "".join("data: " + json.dumps(e) + "\n\n" for e in events).encode()
    handler.send_response(200)
    handler.send_header("Content-Type", "text/event-stream")
    handler.send_header("Content-Length", str(len(body)))
    handler.end_headers()
    handler.wfile.write(body)


class FakeModel(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length)
        try:
            payload = json.loads(raw.decode("utf-8"))
        except Exception:
            payload = {}
        blob = json.dumps(payload, ensure_ascii=False)
        prompt = ""
        for marker in ("QUEUE-A", "QUEUE-B", "QUEUE-C"):
            if marker in blob:
                prompt = marker
                break
        with lock:
            state["active"] += 1
            state["maxActive"] = max(state["maxActive"], state["active"])
            if prompt and prompt not in state["order"]:
                state["order"].append(prompt)
        time.sleep(0.6 if prompt else 0.05)
        with lock:
            state["active"] -= 1
        sse(self, [
            {"id": "x", "model": "fake-queue",
             "choices": [{"index": 0,
                          "delta": {"role": "assistant",
                                    "content": "QUEUE-DONE" + (f" {prompt}" if prompt else "")}}]},
            {"id": "x", "model": "fake-queue", "choices": [],
             "usage": {"prompt_tokens": 100, "completion_tokens": 5}},
        ])


def wait_bridge(timeout=90):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            return call("GET", "/state", timeout=3)
        except Exception:
            time.sleep(0.5)
    return None


def app_bundle():
    hits = glob.glob(os.path.expanduser(
        "~/Library/Developer/Xcode/DerivedData/Desire-*/Build/Products/Debug/Desire.app"))
    if not hits:
        return None
    return max(hits, key=os.path.getmtime)


def main() -> int:
    guard_single_dev_instance()
    data_dir = instance_data_dir()
    if not data_dir:
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    app = app_bundle()
    if not app:
        print("✗ 找不到 Debug 构建")
        return 2
    model = http.server.ThreadingHTTPServer(("127.0.0.1", MODEL_PORT), FakeModel)
    threading.Thread(target=model.serve_forever, daemon=True).start()

    original_profile = call("GET", "/ai/profiles").get("active")
    original_concurrency = call("GET", "/resident/concurrency").get("maxConcurrent")
    profile_id = None
    tag = f"queue-{int(time.time()) % 1000000}"
    try:
        created = call("POST", "/ai/profiles", {
            "name": tag,
            "endpoint": f"http://127.0.0.1:{MODEL_PORT}/v1/chat/completions",
            "model": "fake-queue",
            "key": "queue-key-1234567890",
            "apiFormat": "openai",
        })
        profile_id = created.get("id")
        ok("临时模型档案创建", bool(profile_id), str(created))
        if profile_id:
            call("POST", "/ai/profiles/activate", {"id": profile_id})
        time.sleep(1.2)

        set_limit = call("POST", "/resident/concurrency", {"maxConcurrent": 1})
        ok("并发设置回显 1", set_limit.get("maxConcurrent") == 1, str(set_limit))

        simulated = call("POST", "/resident/queue/simulate", {"entries": [
            {"title": "Queue A", "prompt": f"QUEUE-A {tag}", "priority": 0},
            {"title": "Queue B", "prompt": f"QUEUE-B {tag}", "priority": 1},
            {"title": "Queue C", "prompt": f"QUEUE-C {tag}", "priority": 2},
        ]})
        ok("入队 3 项", len(simulated.get("ids") or []) == 3, str(simulated)[:300])
        status = call("GET", "/resident/status")
        queue = status.get("queue") or []
        ok("状态显示 queued=3 且并发=1",
           status.get("queued") == 3 and status.get("maxConcurrent") == 1,
           str(status)[:400])
        ok("队列顺序 A/B/C",
           [row.get("title") for row in sorted(queue, key=lambda r: r.get("position", 0))]
           == ["Queue A", "Queue B", "Queue C"], str(queue))

        # SIGKILL：等待队列文件已原子落盘（入队即写）
        pids = pids_with_data_dir(data_dir)
        ok("找到测试实例 pid", bool(pids))
        for pid in pids:
            try:
                os.kill(pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
        deadline = time.time() + 20
        while time.time() < deadline and pids_with_data_dir(data_dir):
            time.sleep(0.3)
        ok("SIGKILL 后进程消失", not pids_with_data_dir(data_dir))

        subprocess.run(["open", "-g", app, "--args", "--automation",
                        f"--data-dir={data_dir}"], check=True)
        state_after = wait_bridge(90)
        ok("重启：桥回来", state_after is not None)

        deadline = time.time() + 60
        while time.time() < deadline:
            if len(state["order"]) >= 3 and not (call("GET", "/resident/status").get("queued") or 0):
                break
            time.sleep(0.5)
        ok("重启后按原顺序接管 A→B→C",
           state["order"] == ["QUEUE-A", "QUEUE-B", "QUEUE-C"], str(state["order"]))
        ok("并发=1：同时最多 1 个请求", state["maxActive"] == 1, str(state["maxActive"]))
        final_status = call("GET", "/resident/status")
        ok("队列已清空", (final_status.get("queued") or 0) == 0, str(final_status)[:300])

        call("POST", "/resident/queue/clear", {})
    finally:
        try:
            call("POST", "/resident/queue/clear", {})
            call("POST", "/resident/concurrency",
                 {"maxConcurrent": int(original_concurrency or 2)})
        except Exception:
            pass
        if profile_id:
            try:
                if original_profile:
                    call("POST", "/ai/profiles/activate", {"id": original_profile})
                call("POST", "/ai/profiles/delete", {"id": profile_id})
            except Exception:
                pass
        model.shutdown()

    failed = [label for label, passed in checks if not passed]
    print(f"\n常驻队列 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
