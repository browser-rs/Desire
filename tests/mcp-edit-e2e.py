#!/usr/bin/env python3
"""MCP 服务器生命周期 E2E（v0.9.2 件 6）：重名拒绝、编辑并重连、stdio 返回自己的 id、
日志端点可读。前置：封闭实例。"""
import json, os, sys, time, urllib.request

BASE = os.environ.get("DESIRE_BASE", "http://127.0.0.1:8799")
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(path, payload=None, timeout=20):
    data = json.dumps(payload).encode() if payload is not None else None
    req = urllib.request.Request(BASE + path, data=data,
                                 headers={"Content-Type": "application/json"})
    with opener.open(req, timeout=timeout) as resp:
        return json.load(resp)


def server_row(name):
    for row in call("/mcp").get("servers", []):
        if row.get("name") == name:
            return row
    return None


def main() -> int:
    state = call("/state")
    if (state.get("startup") or {}).get("prefs") != "isolated":
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    tag = str(int(time.time() * 1000) % 1_000_000)
    name = f"mcp-edit-{tag}"
    try:
        first = call("/mcp/add", {"name": name, "url": "http://127.0.0.1:9/mcp"})
        ok("添加 HTTP 服务器", first.get("ok") is True and bool(first.get("id")), first)
        dup = call("/mcp/add", {"name": name, "url": "http://127.0.0.1:9/mcp"})
        ok("重名被拒", "duplicate" in (dup.get("error") or ""), dup)

        stdio_name = f"mcp-stdio-{tag}"
        std = call("/mcp/add", {"name": stdio_name, "command": "python3 -c 'pass'"})
        ok("添加 stdio 返回自己的 id",
           std.get("ok") is True and std.get("id") and std.get("id") != first.get("id"), std)

        updated = call("/mcp/update", {"name": name, "newName": name + "-2",
                                       "url": "http://127.0.0.1:8/mcp"})
        ok("编辑服务器", updated.get("ok") is True, updated)
        row = server_row(name + "-2")
        ok("新名字与 URL 生效",
           row is not None and row.get("url") == "http://127.0.0.1:8/mcp", row)

        log = call("/mcp/log?server=" + name + "-2")
        ok("日志端点可读", "log" in log and "status" in log, log)
    finally:
        for n in (name, name + "-2", f"mcp-stdio-{tag}"):
            try:
                call("/mcp/remove", {"name": n})
            except Exception:
                pass

    failed = [label for label, good in checks if not good]
    print(f"\nMCP 生命周期 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
