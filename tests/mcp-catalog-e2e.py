#!/usr/bin/env python3
r"""MCP 提示与资源工作台 E2E（v0.9.28 ②-1）。

起一个假 stdio MCP 服务器（prompts/list + resources/list / get / read），
经桥验证：目录解析与排序、必填参数本地拦截且不调用服务器、未知参数忽略、
渲染文本/角色前缀/20,000 截断、资源 60,000 截断与 binary 说明、未知 URI 不调用、
refresh 后看到新增 prompt、未知 server 报错、mcpcatalog 离屏快照。

用法：python3 tests/mcp-catalog-e2e.py（bash tests/run-targeted.sh mcp-catalog）
前置：封闭实例（run-targeted 起）。不占前台。
"""
import json
import os
import pathlib
import shutil
import sys
import tempfile
import time
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []

MCP_SERVER = r'''
import json, os, sys
marker = sys.argv[1] if len(sys.argv) > 1 else ""
call_log = sys.argv[2] if len(sys.argv) > 2 else ""

def send(msg):
    sys.stdout.write(json.dumps(msg) + "\n")
    sys.stdout.flush()

def log_call(entry):
    if call_log:
        with open(call_log, "a", encoding="utf-8") as f:
            f.write(json.dumps(entry) + "\n")

def prompt_list():
    prompts = [
        {"name": "summarize", "description": "Summarize text", "arguments": [
            {"name": "topic", "description": "Topic to summarize", "required": True},
            {"name": "style", "description": "Optional style", "required": False},
        ]},
        {"name": "huge", "description": "Huge prompt", "arguments": []},
    ]
    if marker and os.path.exists(marker):
        prompts.append({"name": "release", "description": "Release notes added later",
                        "arguments": []})
    return prompts

def resource_list():
    return [
        {"uri": "file:///docs/readme.md", "name": "readme.md",
         "description": "Readme doc", "mimeType": "text/plain"},
        {"uri": "file:///docs/big.txt", "name": "big.txt",
         "description": "Large doc", "mimeType": "text/plain"},
        {"uri": "file:///docs/blob.bin", "description": "Binary blob",
         "mimeType": "application/octet-stream"},
    ]

for line in sys.stdin:
    try:
        msg = json.loads(line)
    except Exception:
        continue
    method = msg.get("method")
    ident = msg.get("id")
    params = msg.get("params") or {}
    if method == "initialize":
        send({"jsonrpc": "2.0", "id": ident, "result": {
            "protocolVersion": "2025-03-26",
            "capabilities": {"tools": {}, "prompts": {}, "resources": {}},
            "serverInfo": {"name": "catalogprobe", "version": "1"}}})
    elif method == "tools/list":
        send({"jsonrpc": "2.0", "id": ident, "result": {"tools": [
            {"name": "ping", "description": "ping",
             "inputSchema": {"type": "object", "properties": {}},
             "annotations": {"readOnlyHint": True}}]}})
    elif method == "prompts/list":
        send({"jsonrpc": "2.0", "id": ident, "result": {"prompts": prompt_list()}})
    elif method == "resources/list":
        send({"jsonrpc": "2.0", "id": ident, "result": {"resources": resource_list()}})
    elif method == "prompts/get":
        name = params.get("name")
        args = params.get("arguments") or {}
        log_call({"method": "prompts/get", "name": name, "arguments": args})
        if name == "huge":
            messages = [{"role": "user",
                         "content": {"type": "text", "text": "y" * 25000}}]
        elif name == "summarize":
            messages = [
                {"role": "user", "content": {"type": "text", "text":
                    "Summarize topic=" + args.get("topic", "") + " style=" +
                    args.get("style", "") + " args=" + json.dumps(args, sort_keys=True)}},
                {"role": "assistant", "content": {"type": "text", "text": "Rendered body"}},
            ]
        elif name == "release":
            messages = [{"role": "user",
                         "content": {"type": "text", "text": "Release prompt body"}}]
        else:
            send({"jsonrpc": "2.0", "id": ident, "error": {"code": -32602, "message": "unknown prompt"}})
            continue
        send({"jsonrpc": "2.0", "id": ident, "result": {"messages": messages}})
    elif method == "resources/read":
        uri = params.get("uri")
        log_call({"method": "resources/read", "uri": uri})
        if uri == "file:///docs/big.txt":
            contents = [{"uri": uri, "mimeType": "text/plain", "text": "x" * 65000}]
        elif uri == "file:///docs/blob.bin":
            contents = [{"uri": uri, "mimeType": "application/octet-stream", "blob": "QUJD"}]
        elif uri == "file:///docs/readme.md":
            contents = [{"uri": uri, "mimeType": "text/plain", "text": "Readme body"}]
        else:
            send({"jsonrpc": "2.0", "id": ident, "error": {"code": -32602, "message": "unknown resource"}})
            continue
        send({"jsonrpc": "2.0", "id": ident, "result": {"contents": contents}})
    elif ident is not None:
        send({"jsonrpc": "2.0", "id": ident, "result": {}})
'''


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def wait_until(fn, timeout=20, interval=0.25):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        try:
            last = fn()
            if last:
                return last
        except Exception as exc:  # transient during connect
            last = exc
        time.sleep(interval)
    return last


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    tag = str(int(time.time() * 1000) % 1_000_000)
    server_name = f"catalogprobe-{tag}"
    workdir = tempfile.mkdtemp(prefix="mcp-catalog-")
    script_path = os.path.join(workdir, "server.py")
    marker_path = os.path.join(workdir, "add_release.flag")
    log_path = os.path.join(workdir, "calls.jsonl")
    with open(script_path, "w", encoding="utf-8") as handle:
        handle.write(MCP_SERVER)
    try:
        call("POST", "/mcp/remove", {"name": server_name})
        added = call("POST", "/mcp/add", {
            "name": server_name,
            "command": f'python3 "{script_path}" "{marker_path}" "{log_path}"',
        })
        ok("添加假 stdio MCP 服务器", added.get("ok") is True, added)

        def ready_catalog():
            payload = call("GET", f"/mcp/catalog?server={server_name}")
            if payload.get("ok") and len(payload.get("prompts") or []) >= 2 \
                    and len(payload.get("resources") or []) >= 3:
                return payload
            return None

        catalog = wait_until(ready_catalog, timeout=25)
        if not catalog:
            print("✗ MCP 服务器未就绪:", call("GET", f"/mcp/log?server={server_name}"))
            return 1
        prompts = catalog.get("prompts") or []
        resources = catalog.get("resources") or []
        summarize = next((p for p in prompts if p.get("name") == "summarize"), {})
        args = summarize.get("arguments") or []
        readme = next((r for r in resources if r.get("uri") == "file:///docs/readme.md"), {})
        blob = next((r for r in resources if r.get("uri") == "file:///docs/blob.bin"), {})
        ok("GET /mcp/catalog 返回排序后的 prompts/resources 与参数声明",
           catalog.get("server") == server_name
           and [p.get("name") for p in prompts] == ["huge", "summarize"]
           and summarize.get("description") == "Summarize text"
           and len(args) == 2
           and args[0] == {"name": "topic", "description": "Topic to summarize",
                           "required": True}
           and args[1] == {"name": "style", "description": "Optional style",
                           "required": False}
           and [r.get("uri") for r in resources]
               == ["file:///docs/big.txt", "file:///docs/blob.bin",
                   "file:///docs/readme.md"]
           and readme.get("name") == "readme.md"
           and readme.get("mimeType") == "text/plain"
           and blob.get("name") is None
           and blob.get("mimeType") == "application/octet-stream",
           catalog)

        unknown_catalog = call("GET", "/mcp/catalog?server=missing-catalog-probe")
        ok("未知 server 的 /mcp/catalog 报错",
           unknown_catalog.get("ok") is False
           and unknown_catalog.get("error") == "unknown MCP server: missing-catalog-probe",
           unknown_catalog)

        missing = call("POST", "/mcp/prompt", {
            "server": server_name, "name": "summarize",
            "arguments": {"style": "short"},
        })
        ok("缺 required 参数在本地拦截且不调用服务器",
           missing.get("ok") is False
           and str(missing.get("error", "")).startswith("Error:")
           and "topic" in str(missing.get("error", ""))
           and not os.path.exists(log_path),
           (missing, os.path.exists(log_path)))

        blank = call("POST", "/mcp/prompt", {
            "server": server_name, "name": "summarize",
            "arguments": {"topic": "   "},
        })
        ok("空白 required 参数同样拦截且仍无服务器调用",
           blank.get("ok") is False and "topic" in str(blank.get("error", ""))
           and not os.path.exists(log_path),
           (blank, os.path.exists(log_path)))

        rendered = call("POST", "/mcp/prompt", {
            "server": server_name, "name": "summarize",
            "arguments": {"topic": " MCP ", "style": " short ", "extra": "ignored"},
        })
        rendered_text = rendered.get("text") or ""
        ok("/mcp/prompt 渲染角色前缀文本、trim 参数且忽略未知参数",
           rendered.get("ok") is True and rendered.get("truncated") is False
           and "[user] Summarize topic=MCP style=short" in rendered_text
           and "[assistant] Rendered body" in rendered_text
           and '"style": "short"' in rendered_text
           and '"topic": "MCP"' in rendered_text
           and "extra" not in rendered_text
           and "ignored" not in rendered_text,
           rendered_text[:300])

        huge = call("POST", "/mcp/prompt", {
            "server": server_name, "name": "huge", "arguments": {},
        })
        ok("/mcp/prompt 超过 20,000 字符截断并标记 truncated",
           huge.get("ok") is True and huge.get("truncated") is True
           and len(huge.get("text") or "") == 20000,
           {k: (v if k != "text" else len(v or "")) for k, v in huge.items()})

        unknown_prompt = call("POST", "/mcp/prompt", {
            "server": server_name, "name": "nope", "arguments": {},
        })
        ok("未知 prompt 返回 Error: 前缀错误",
           unknown_prompt.get("ok") is False
           and str(unknown_prompt.get("error", "")).startswith("Error:")
           and "unknown" in str(unknown_prompt.get("error", "")),
           unknown_prompt)

        unknown_prompt_server = call("POST", "/mcp/prompt", {
            "server": "missing-prompt-probe", "name": "summarize",
        })
        ok("未知 server 的 /mcp/prompt 返回 Error: 前缀错误",
           unknown_prompt_server.get("ok") is False
           and str(unknown_prompt_server.get("error", "")).startswith("Error:")
           and "unknown MCP server" in str(unknown_prompt_server.get("error", "")),
           unknown_prompt_server)

        readme_res = call("POST", "/mcp/resource", {
            "server": server_name, "uri": "file:///docs/readme.md",
        })
        ok("/mcp/resource 读取文本资源",
           readme_res.get("ok") is True
           and readme_res.get("text") == "Readme body"
           and readme_res.get("truncated") is False,
           readme_res)

        big_res = call("POST", "/mcp/resource", {
            "server": server_name, "uri": "file:///docs/big.txt",
        })
        ok("/mcp/resource 超过 60,000 字符截断并标记 truncated",
           big_res.get("ok") is True and big_res.get("truncated") is True
           and len(big_res.get("text") or "") == 60000,
           {k: (v if k != "text" else len(v or "")) for k, v in big_res.items()})

        blob_res = call("POST", "/mcp/resource", {
            "server": server_name, "uri": "file:///docs/blob.bin",
        })
        ok("/mcp/resource 二进制资源按现有说明展示",
           blob_res.get("ok") is True and blob_res.get("truncated") is False
           and "binary resource" in (blob_res.get("text") or "")
           and "4 base64 chars" in (blob_res.get("text") or ""),
           blob_res)

        calls_before = []
        if os.path.exists(log_path):
            with open(log_path, encoding="utf-8") as handle:
                calls_before = handle.read().splitlines()
        unknown_uri = call("POST", "/mcp/resource", {
            "server": server_name, "uri": "file:///docs/missing.txt",
        })
        calls_after = []
        if os.path.exists(log_path):
            with open(log_path, encoding="utf-8") as handle:
                calls_after = handle.read().splitlines()
        ok("未知 URI 报错且不调用服务器",
           unknown_uri.get("ok") is False
           and str(unknown_uri.get("error", "")).startswith("Error:")
           and "unknown" in str(unknown_uri.get("error", ""))
           and calls_after == calls_before,
           unknown_uri)

        unknown_res_server = call("POST", "/mcp/resource", {
            "server": "missing-resource-probe", "uri": "file:///docs/readme.md",
        })
        ok("未知 server 的 /mcp/resource 返回 Error: 前缀错误",
           unknown_res_server.get("ok") is False
           and str(unknown_res_server.get("error", "")).startswith("Error:"),
           unknown_res_server)

        marker_before = call("GET", f"/mcp/catalog?server={server_name}")
        ok("刷新前目录不含新增 prompt",
           all(p.get("name") != "release"
               for p in (marker_before.get("prompts") or [])), marker_before)
        with open(marker_path, "w", encoding="utf-8") as handle:
            handle.write("go")
        refreshed = call("POST", "/mcp/catalog/refresh", {"server": server_name})
        refreshed_names = [p.get("name") for p in refreshed.get("prompts") or []]
        after = call("GET", f"/mcp/catalog?server={server_name}")
        after_names = [p.get("name") for p in after.get("prompts") or []]
        release_prompt = call("POST", "/mcp/prompt", {
            "server": server_name, "name": "release", "arguments": {},
        })
        ok("/mcp/catalog/refresh 替换缓存并看到新增 prompt",
           refreshed.get("ok") is True
           and refreshed_names == ["huge", "release", "summarize"]
           and after_names == refreshed_names
           and len(after.get("resources") or []) == 3
           and release_prompt.get("ok") is True
           and "Release prompt body" in (release_prompt.get("text") or ""),
           (refreshed, after, release_prompt))

        refresh_unknown = call("POST", "/mcp/catalog/refresh",
                               {"server": "missing-refresh-probe"})
        ok("未知 server 的 refresh 返回 Error: 前缀错误",
           refresh_unknown.get("ok") is False
           and str(refresh_unknown.get("error", "")).startswith("Error:"),
           refresh_unknown)

        mcp_state = call("GET", "/mcp")
        server_row = next((s for s in mcp_state.get("servers") or []
                           if s.get("name") == server_name), {})
        ok("/mcp 列表同步显示 refreshed prompts/resources 与工具",
           set(server_row.get("prompts") or []) == {"huge", "release", "summarize"}
           and set(server_row.get("resources") or [])
               == {"file:///docs/readme.md", "file:///docs/big.txt",
                   "file:///docs/blob.bin"}
           and any("ping" in t.lower() for t in (mcp_state.get("tools") or []))
           and any("ping" in t.lower() for t in (server_row.get("tools") or [])),
           server_row)

        shot = call("GET", "/panel/snapshot?name=mcpcatalog", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("mcpcatalog 离屏快照可拍（含 fixture prompt/resource）",
           shot_path.is_file() and shot_path.stat().st_size > 1000
           and shot.get("prompts") == 1 and shot.get("resources") == 2,
           json.dumps({k: v for k, v in shot.items() if k != "path"},
                      ensure_ascii=False))
    finally:
        try:
            call("POST", "/mcp/remove", {"name": server_name})
        except Exception:
            pass
        try:
            shutil.rmtree(workdir, ignore_errors=True)
        except Exception:
            pass
    failed = [label for label, good in checks if not good]
    print(f"\nMCP 工作台 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
