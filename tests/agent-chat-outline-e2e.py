#!/usr/bin/env python3
"""Agent 聊天窗口 UI E2E（消息队列多条/修改、回合折叠展开、消息条预览）。

封闭实例 + 无障碍树（锁屏 / 无辅助功能权限自动跳过，退出码 3）：
- `/diag/agent-queue` 种 3 条排队消息 → 三条都可见 → 就地编辑第二条并保存
  （服务端回读新文本）→ 取消编辑不落盘 → 删除第三条；
- 导入 3 轮对话夹具 → 每轮有折叠条 → 折叠后显示回复预览、展开后恢复 →
  左侧消息条刻度存在，点击折叠中的轮会展开并弹出预览卡。

用法：python3 tests/agent-chat-outline-e2e.py
前置：封闭实例（bash tests/run-targeted.sh agent-chat-outline）。
"""
import json
import os
import pathlib
import subprocess
import sys
import time
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import dev_pid, guard_single_dev_instance, instance_data_dir, with_foreground  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parents[1]
BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
AX_TOOL = "/tmp/desire-agent-chat-axfield"
AX_SOURCE = ROOT / "tools" / "axfield.swift"
AX_PRESS_TOOL = "/tmp/desire-agent-chat-axpress"
AX_PRESS_SOURCE = ROOT / "tools" / "axpress.swift"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:500]}"), flush=True)


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def build_tool(source, target):
    if os.path.exists(target) and os.path.getmtime(target) >= os.path.getmtime(source):
        return
    result = subprocess.run(["xcrun", "swiftc", "-O", str(source), "-o", target],
                            capture_output=True, text=True, timeout=180)
    if result.returncode != 0 or not os.path.exists(target):
        raise RuntimeError(f"无法编译 AX 工具：{result.stderr[-400:]}")


def press_named(pid, label):
    result = subprocess.run([AX_PRESS_TOOL, str(pid), label],
                            capture_output=True, text=True, timeout=30)
    return result.returncode == 0


def ax(pid, *args):
    result = subprocess.run([AX_TOOL, str(pid), *args],
                            capture_output=True, text=True, timeout=30)
    out = result.stdout[:-1] if result.stdout.endswith("\n") else result.stdout
    return result.returncode, out


def wait_for(pid, identifier, timeout=15.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if ax(pid, "get", identifier)[0] == 0:
            return True
        time.sleep(0.2)
    return False


def wait_until(fn, timeout=8.0, interval=0.2):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        last = fn()
        if last:
            return last
        time.sleep(interval)
    return last


def screen_locked():
    try:
        return (call("GET", "/state", timeout=5).get("focus") or {}).get("from") == "com.apple.loginwindow"
    except Exception:
        return True


def ui_skip_reason(pid):
    if screen_locked():
        return "屏幕已锁定，读不到界面的无障碍树"
    code, out = ax(pid, "ping", "-")
    if code != 0:
        return f"读不到实例的窗口列表，多半是没有辅助功能权限（{out}）"
    return None


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例")
        return 2
    pid = dev_pid()
    try:
        build_tool(AX_SOURCE, AX_TOOL)
        build_tool(AX_PRESS_SOURCE, AX_PRESS_TOOL)
    except Exception as exc:
        print(f"－ {exc}（跳过）")
        return 3
    reason = ui_skip_reason(pid)
    if reason:
        print("－ " + reason + "（跳过，不计失败）")
        return 3

    queue_ids = []
    imported_id = ""
    with with_foreground() as active:
        if not active:
            print("－ 未能把封闭实例切到前台（可能是锁屏），跳过界面检查（不计失败）")
            return 3
        try:
            # 打开智能体面板：首启若显示三步引导，先“跳过”进入聊天主界面。
            call("POST", "/agent/new", {})
            call("POST", "/command", {"name": "toggleAgentPanel"})
            time.sleep(0.8)
            if press_named(pid, "跳过"):
                time.sleep(0.5)

            # ---- 1) 多条排队消息 + 修改 ----
            texts = ["第一条排队消息", "第二条排队消息", "第三条排队消息"]
            seeded = call("POST", "/diag/agent-queue", {"action": "seed", "texts": texts})
            queue_ids = [row.get("id", "") for row in (seeded.get("queue") or [])]
            ok("DEBUG 种入 3 条排队消息",
               seeded.get("ok") is True and len(queue_ids) == 3 and all(queue_ids), seeded)
            if len(queue_ids) != 3:
                return 1
            ok("排队消息条出现", wait_for(pid, "agent.queue.strip", 10))
            for idx, qid in enumerate(queue_ids):
                ok(f"第 {idx + 1} 条排队行可见",
                   wait_for(pid, f"agent.queue.text.{qid}", 8)
                   and texts[idx] in ax(pid, "get", f"agent.queue.text.{qid}")[1])

            q2 = queue_ids[1]
            ok("按下编辑按钮", ax(pid, "press", f"agent.queue.edit.{q2}")[0] == 0)
            ok("编辑输入框出现", wait_for(pid, f"agent.queue.field.{q2}", 8))
            edited = "第二条排队消息 EDITED"
            ok("输入编辑内容", ax(pid, "set", f"agent.queue.field.{q2}", edited)[0] == 0)
            time.sleep(0.25)
            ok("保存编辑", ax(pid, "press", f"agent.queue.save.{q2}")[0] == 0)

            def edited_saved():
                rows = call("POST", "/diag/agent-queue", {"action": "state"}).get("queue") or []
                return next((r for r in rows if r.get("id") == q2), None)

            row2 = wait_until(lambda: (lambda r: r if r and r.get("text") == edited else None)(edited_saved()))
            ok("编辑已写入队列（服务端回读）", bool(row2), row2)
            ok("编辑后 UI 文本更新",
               wait_until(lambda: edited in ax(pid, "get", f"agent.queue.text.{q2}")[1]))

            q1 = queue_ids[0]
            ok("再次进入编辑", ax(pid, "press", f"agent.queue.edit.{q1}")[0] == 0
               and wait_for(pid, f"agent.queue.field.{q1}", 8))
            ok("修改草稿并取消", ax(pid, "set", f"agent.queue.field.{q1}", "不应保存")[0] == 0
               and ax(pid, "press", f"agent.queue.cancel.{q1}")[0] == 0)
            time.sleep(0.35)
            rows = call("POST", "/diag/agent-queue", {"action": "state"}).get("queue") or []
            ok("取消编辑不修改队列文本",
               next((r.get("text") for r in rows if r.get("id") == q1), "") == texts[0], rows)

            q3 = queue_ids[2]
            ok("删除第三条排队", ax(pid, "press", f"agent.queue.remove.{q3}")[0] == 0)
            ok("队列剩两条", wait_until(
                lambda: len(call("POST", "/diag/agent-queue", {"action": "state"}).get("queue") or []) == 2))
            call("POST", "/diag/agent-queue", {"action": "clear"})

            # ---- 2) 导入多轮对话夹具 ----
            stamp = int(time.time())
            raw_ids = {k: str(uuid.uuid4()) for k in ("u1", "u2", "u3", "a1", "a2", "a3")}
            payload = {
                "format": "desire-conversation/1",
                "exportedAt": stamp + 200,
                "title": "agent chat outline fixture",
                "model": "fake-chat-ui",
                "messages": [
                    {"id": raw_ids["u1"], "role": "user", "content": "第一轮：查看消息条",
                     "createdAt": stamp},
                    {"id": raw_ids["a1"], "role": "assistant", "content": "第一轮回复 ALPHA-UNIQUE",
                     "createdAt": stamp + 66,
                     "toolCalls": [{"id": "call-chat-ui-1", "type": "function",
                                    "function": {"name": "readFile", "arguments": "{}"}}]},
                    {"id": str(uuid.uuid4()), "role": "tool", "content": "tool result",
                     "toolCallId": "call-chat-ui-1", "toolName": "readFile",
                     "createdAt": stamp + 66},
                    {"id": raw_ids["u2"], "role": "user", "content": "第二轮：折叠与展开",
                     "createdAt": stamp + 70},
                    {"id": raw_ids["a2"], "role": "assistant", "content": "第二轮回复 BETA-UNIQUE",
                     "createdAt": stamp + 72},
                    {"id": raw_ids["u3"], "role": "user", "content": "第三轮：消息条跳转",
                     "createdAt": stamp + 80},
                    {"id": raw_ids["a3"], "role": "assistant", "content": "第三轮回复 GAMMA-UNIQUE",
                     "createdAt": stamp + 85},
                ],
            }
            imported = call("POST", "/agent/conversations/import",
                            {"json": json.dumps(payload, ensure_ascii=False)})
            imported_id = imported.get("id") or ""
            ok("导入多轮对话夹具", imported.get("ok") is True and bool(imported_id), imported)
            rows = call("GET", "/agent/messages").get("messages") or []

            def uid(marker):
                for item in rows:
                    if item.get("role") == "user" and marker in (item.get("content") or ""):
                        return item.get("id")
                return None

            u1, u2, u3 = uid("第一轮"), uid("第二轮"), uid("第三轮")
            ok("导入后三轮用户消息 id 可定位", bool(u1 and u2 and u3), rows)
            if not (u1 and u2 and u3):
                return 1
            for label, uid_value in (("第一轮", u1), ("第二轮", u2), ("第三轮", u3)):
                ok(f"{label} 折叠条出现", wait_for(pid, f"agent.turn.toggle.{uid_value}", 12))

            ok("初始未折叠（无预览）", ax(pid, "get", f"agent.turn.preview.{u1}")[0] != 0)
            ok("初始可见 ALPHA 回复", ax(pid, "text", "ALPHA-UNIQUE")[0] == 0)

            ok("折叠第一轮", ax(pid, "press", f"agent.turn.toggle.{u1}")[0] == 0)
            ok("折叠后显示预览", wait_for(pid, f"agent.turn.preview.{u1}", 8))
            code, preview = ax(pid, "get", f"agent.turn.preview.{u1}")
            ok("折叠预览包含回答摘要", code == 0 and "ALPHA-UNIQUE" in preview, preview)
            ok("再次展开第一轮", ax(pid, "press", f"agent.turn.toggle.{u1}")[0] == 0)
            ok("展开后预览消失", wait_until(
                lambda: ax(pid, "get", f"agent.turn.preview.{u1}")[0] != 0, 6))

            # ---- 3) 左侧消息条 ----
            ok("消息条刻度存在", wait_for(pid, "agent.outline.tick.0", 8)
               and ax(pid, "get", "agent.outline.tick.1")[0] == 0
               and ax(pid, "get", "agent.outline.tick.2")[0] == 0)

            ok("折叠第二轮", ax(pid, "press", f"agent.turn.toggle.{u2}")[0] == 0
               and wait_for(pid, f"agent.turn.preview.{u2}", 8))
            ok("点击第二轮刻度", ax(pid, "press", "agent.outline.tick.1")[0] == 0)
            ok("消息条预览卡出现", wait_for(pid, "agent.outline.preview", 6))
            code, card = ax(pid, "get", "agent.outline.preview")
            ok("消息条预览含用户/回答摘要",
               code == 0 and "第二轮" in card and "BETA-UNIQUE" in card, card)
            ok("点刻度会展开折叠的轮", wait_until(
                lambda: ax(pid, "get", f"agent.turn.preview.{u2}")[0] != 0, 6))

            failed = [label for label, passed in checks if not passed]
            print(f"\nagent-chat-outline E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
            for label in failed:
                print("  ✗", label)
            return 0 if not failed else 1
        finally:
            try:
                call("POST", "/diag/agent-queue", {"action": "clear"})
            except Exception:
                pass
            try:
                call("POST", "/agent/new", {})
                if imported_id:
                    call("POST", "/conversations/delete", {"id": imported_id})
            except Exception:
                pass
            try:
                call("POST", "/command", {"name": "toggleAgentPanel"})
            except Exception:
                pass

if __name__ == "__main__":
    sys.exit(main())
