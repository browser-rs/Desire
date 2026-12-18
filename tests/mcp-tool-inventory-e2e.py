#!/usr/bin/env python3
"""MCP 工具清单快照与变更审查 E2E（v0.9.40 A-11）。

覆盖：首次连接建立基线；工具表新增/移除/schema/描述/风险升级差异；
禁用工具不产生差异；accept 无 confirm 拒绝、确认后清零且不改工具设置；
无快照服务器 accept → no-snapshot；摘要不落描述原文；mcptoolinventory 快照。
前置：封闭实例；假 stdio MCP 服务器；不联网、不占前台。
"""
import json
import os
import pathlib
import shutil
import sys
import tempfile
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

MCP_SERVER = r'''
import json, sys
state_path = sys.argv[1]

def send(msg):
    sys.stdout.write(json.dumps(msg) + "\n")
    sys.stdout.flush()

def load_tools():
    try:
        with open(state_path, "r", encoding="utf-8") as f:
            data = json.load(f)
        tools = data.get("tools")
        return tools if isinstance(tools, list) else []
    except Exception:
        return []

for line in sys.stdin:
    try:
        msg = json.loads(line)
    except Exception:
        continue
    method = msg.get("method")
    ident = msg.get("id")
    if method == "initialize":
        send({"jsonrpc": "2.0", "id": ident, "result": {
            "protocolVersion": "2025-06-18",
            "capabilities": {"tools": {}},
            "serverInfo": {"name": "inventoryprobe", "version": "1"}}})
    elif method == "tools/list":
        send({"jsonrpc": "2.0", "id": ident, "result": {"tools": load_tools()}})
    elif ident is not None:
        send({"jsonrpc": "2.0", "id": ident, "result": {}})
'''


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:400]}"), flush=True)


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


def wait_until(fn, timeout=25, interval=0.25):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        try:
            last = fn()
            if last:
                return last
        except Exception as exc:
            last = exc
        time.sleep(interval)
    return last


def tool(name, desc, schema=None, read_only=None, destructive=None):
    item = {"name": name, "description": desc,
            "inputSchema": schema or {"type": "object", "properties": {}}}
    ann = {}
    if read_only is not None:
        ann["readOnlyHint"] = read_only
    if destructive is not None:
        ann["destructiveHint"] = destructive
    if ann:
        item["annotations"] = ann
    return item


def summary_for(name):
    payload = call("GET", "/mcp/inventory?server=" + urllib.parse.quote(name))
    if payload.get("ok") is not True:
        return payload
    rows = payload.get("servers") or []
    return rows[0] if rows else None


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    data_dir = startup.get("dataDir") or instance_data_dir() or ""
    if startup.get("prefs") != "isolated" or not data_dir:
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    tag = uuid.uuid4().hex[:8]
    name = f"inventory-{tag}"
    dead_name = f"inventory-dead-{tag}"
    sentinel = f"TOOL_DESCRIPTION_SENTINEL_{tag}"
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-a11-inventory-"))
    script = work / "mcp_server.py"
    state = work / "state.json"
    script.write_text(MCP_SERVER, encoding="utf-8")

    initial_tools = [
        tool("readDoc", f"read docs {sentinel}",
             {"type": "object", "properties": {"path": {"type": "string"}}},
             True, False),
        tool("search", "search docs", {"type": "object", "properties": {}},
             True, False),
        tool("writeDoc", "write docs", {"type": "object", "properties": {}},
             True, False),
    ]
    state.write_text(json.dumps({"tools": initial_tools}), encoding="utf-8")
    try:
        added = call("POST", "/mcp/add", {
            "name": name,
            "command": f'python3 "{script}" "{state}"',
        })
        ok("添加假 stdio MCP 服务器", added.get("ok") is True, added)

        first = wait_until(lambda: (lambda s: s if isinstance(s, dict)
                                    and isinstance(s.get("baselineAt"), (int, float))
                                    and s.get("toolCount") == 3
                                    and s.get("pending") is False else None)(summary_for(name)))
        ok("首次成功连接自动建立基线（无变更）", bool(first), first)
        if not first:
            return 1
        ok("基线/最新计数与 changes 为空",
           first.get("baselineCount") == 3 and first.get("toolCount") == 3
           and first.get("changes") == [], first)

        # 摘要隐私：不存描述原文，桥响应不含哨兵
        inv_raw = call("GET", "/mcp/inventory?server=" + urllib.parse.quote(name))
        ok("桥响应不含工具 description 原文哨兵", sentinel not in json.dumps(inv_raw), inv_raw)
        storage_hit = None
        for candidate in pathlib.Path(data_dir).rglob("mcp.toolInventory.json"):
            if candidate.is_file():
                storage_hit = candidate
                break
        stored_ok = False
        if storage_hit:
            text = storage_hit.read_text(encoding="utf-8", errors="ignore")
            stored_ok = sentinel not in text and "readDoc" in text
        ok("磁盘快照仅存摘要不含原文哨兵", stored_ok, storage_hit)

        # 更新工具表：新增/移除/schema/描述/风险升级
        next_tools = [
            tool("readDoc", f"read docs changed {sentinel}",
                 {"type": "object", "required": ["path"],
                  "properties": {"path": {"type": "string"}, "limit": {"type": "integer"}}},
                 True, False),
            tool("writeDoc", "write docs", {"type": "object", "properties": {}}),
            tool("newTool", "new tool", {"type": "object", "properties": {}},
                 False, False),
        ]
        state.write_text(json.dumps({"tools": next_tools}), encoding="utf-8")
        rec = call("POST", "/mcp/reconnect", {"name": name})
        ok("重连触发工具表刷新", rec.get("ok") is True or "error" not in rec, rec)
        changed = wait_until(lambda: (lambda s: s if isinstance(s, dict)
                                      and s.get("pending") is True
                                      and s.get("toolCount") == 4 else None)(summary_for(name)),
                             timeout=25)
        ok("重连后检测到变更且 latest 更新", bool(changed), changed)
        if not changed:
            return 1
        by_tool = {c.get("tool"): c for c in (changed.get("changes") or [])}
        counts = changed.get("counts") or {}
        ok("新增/移除工具变更识别",
           "newTool" in by_tool and "added" in (by_tool["newTool"].get("kinds") or [])
           and "search" in by_tool and "removed" in (by_tool["search"].get("kinds") or []),
           changed.get("changes"))
        ok("schema 与描述变更识别",
           "schema-changed" in (by_tool.get("readDoc", {}).get("kinds") or [])
           and "description-changed" in (by_tool.get("readDoc", {}).get("kinds") or []),
           by_tool.get("readDoc"))
        risk_change = by_tool.get("writeDoc", {})
        ok("风险等级升级识别（readonly → dangerous / increased）",
           "risk-changed" in (risk_change.get("kinds") or [])
           and risk_change.get("fromRisk") == "readonly"
           and risk_change.get("toRisk") == "dangerous"
           and risk_change.get("riskDirection") == "increased", risk_change)
        ok("计数与变更一致",
           counts.get("added") == 1 and counts.get("removed") == 1
           and counts.get("schemaChanged") == 1 and counts.get("descriptionChanged") == 1
           and counts.get("riskChanged") == 1 and counts.get("riskIncreased") == 1, counts)
        ok("基线未自动推进", changed.get("baselineCount") == 3, changed)

        # 禁用工具不产生假差异
        toggled = call("POST", "/mcp/tools", {"name": name, "tool": "newTool", "enabled": False})
        ok("禁用新工具成功", toggled.get("ok") is True, toggled)
        after_toggle = summary_for(name)
        ok("用户禁用工具不产生新差异",
           after_toggle.get("pending") is True
           and (after_toggle.get("counts") or {}) == counts, after_toggle)

        # accept 校验与清零
        no_confirm = call("POST", "/mcp/inventory/accept", {"server": name})
        ok("accept 缺 confirm → confirm-required 且 pending 保留",
           no_confirm.get("code") == "confirm-required"
           and summary_for(name).get("pending") is True, no_confirm)
        accepted = call("POST", "/mcp/inventory/accept", {"server": name, "confirm": True})
        ok("accept 成功清零基线", accepted.get("ok") is True
           and accepted.get("cleared") is True, accepted)
        after_accept = summary_for(name)
        ok("accept 后 pending=false/changes 空/基线计数=4",
           after_accept.get("pending") is False
           and after_accept.get("changes") == []
           and after_accept.get("baselineCount") == 4, after_accept)
        # 工具禁用状态未被 accept 改动（仍可用 /mcp/update 等不崩；通过 /mcp 服务器工具列表可见）
        mcp_state = call("GET", "/mcp")
        row = next((r for r in (mcp_state.get("servers") or [])
                    if r.get("name") == name), None)
        ok("accept 不改变服务器启用状态", row is not None and row.get("enabled") is True, row)

        # 再次变更 → 新差异只含新工具；accept 基线仍有效
        third_tools = next_tools + [tool("tool2", "second new tool",
                                         {"type": "object", "properties": {}},
                                         True, False)]
        state.write_text(json.dumps({"tools": third_tools}), encoding="utf-8")
        call("POST", "/mcp/reconnect", {"name": name})
        third = wait_until(lambda: (lambda s: s if isinstance(s, dict)
                                    and s.get("pending") is True
                                    and s.get("toolCount") == 5 else None)(summary_for(name)))
        ok("第二次刷新只显示新增 tool2",
           bool(third) and len(third.get("changes") or []) == 1
           and (third.get("changes") or [{}])[0].get("tool") == "tool2"
           and "added" in ((third.get("changes") or [{}])[0].get("kinds") or []),
           third)

        # 无快照服务器/未知参数错误
        dead = call("POST", "/mcp/add", {"name": dead_name, "url": "http://127.0.0.1:9/mcp"})
        ok("添加无快照 HTTP 服务器", dead.get("ok") is True, dead)
        dead_summary = wait_until(lambda: (lambda s: s if isinstance(s, dict)
                                           and s.get("toolCount") == 0 else None)(summary_for(dead_name)),
                                  timeout=5)
        ok("无快照服务器 summary baselineAt 空/pending false",
           bool(dead_summary) and dead_summary.get("baselineAt") is None
           and dead_summary.get("pending") is False, dead_summary)
        no_snap = call("POST", "/mcp/inventory/accept", {"server": dead_name, "confirm": True})
        ok("无快照 accept → no-snapshot", no_snap.get("code") == "no-snapshot", no_snap)
        unknown = call("GET", "/mcp/inventory?server=missing-" + tag)
        ok("未知服务器 → server-not-found", unknown.get("code") == "server-not-found", unknown)
        bad_accept = call("POST", "/mcp/inventory/accept", {"confirm": True})
        ok("缺 server → invalid-input", bad_accept.get("code") == "invalid-input", bad_accept)

        snap = call("GET", "/panel/snapshot?name=mcptoolinventory")
        ok("mcptoolinventory 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100, snap)
    finally:
        for n in (name, dead_name):
            try:
                call("POST", "/mcp/remove", {"name": n})
            except Exception:
                pass
        shutil.rmtree(work, ignore_errors=True)

    failed = [label for label, good in checks if not good]
    print(f"\nMCP 工具清单审查 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
