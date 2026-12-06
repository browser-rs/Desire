#!/usr/bin/env python3
"""工具链 E2E（v0.8.51 批 2）：顺序执行、失败语义、嵌套守卫、后台 Jobs。

前置：应用以 --automation 运行（Debug 构建；/diag/tool-chain 仅 DEBUG）。
全部步骤只读（listTools / getPageTitle），不碰用户数据。
用法：python3 tests/tool-chain-e2e.py
"""
import http.server
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
import zlib

BASE = os.environ.get("DESIRE_BASE", "http://127.0.0.1:8799")
res = []


def call(path, payload=None, timeout=60):
    data = json.dumps(payload).encode() if payload is not None else None
    req = urllib.request.Request(BASE + path, data=data,
                                 headers={"Content-Type": "application/json"}) if data else None
    if req is None:
        req = BASE + path
    with urllib.request.urlopen(req, timeout=timeout) as response:
        return json.load(response)


def chain(steps, on_error=None, background=None, timeout=60):
    payload = {"steps": steps}
    if on_error:
        payload["onError"] = on_error
    if background is not None:
        payload["background"] = background
    return call("/diag/tool-chain", payload, timeout=timeout)


def check(name, ok, detail=""):
    res.append((name, bool(ok)))
    print(("PASS " if ok else "FAIL ") + name + (" — " + str(detail) if detail else ""))


def main():
    try:
        call("/state", timeout=5)
    except Exception as exc:
        print("app is not running with --automation:", exc)
        return 2

    # 1) 顺序执行（只读三件）
    r = chain([
        {"tool": "listTools", "args": {"query": "read file"}},
        {"tool": "getPageTitle"},
        {"tool": "listTools", "args": {"group": "sync"}},
    ])
    text = r.get("text", "")
    check("三步链完成", "[1] listTools ✓" in text and "[2] getPageTitle ✓" in text
          and "[3] listTools ✓" in text, text[:200])
    check("三步链汇总", "3 succeeded" in text)
    check("成功链不以 Error 开头", not text.startswith("Error:"))

    # 网络工具（v0.8.97）：账本只读 → 设慢速 → 再读账本 → 无 CA 时 mock 明确报错
    # → 关闭。onError=continue，失败也能看到每一步。
    r = chain([
        {"tool": "trafficLog"},
        {"tool": "networkConditions", "args": {"preset": "slow3G"}},
        {"tool": "trafficLog"},
        {"tool": "mockResponse", "args": {"action": "add",
                                          "urlContains": "/v1/user", "body": "{}"}},
        {"tool": "networkConditions", "args": {"enabled": False}},
    ], on_error="continue")
    text = r.get("text", "")
    check("trafficLog 只读账本",
          "[1] trafficLog ✓" in text and "Local proxy:" in text, text[:200])
    check("networkConditions 生效",
          "[2] networkConditions ✓" in text and "slow3G" in text, text[:200])
    check("networkConditions 可关闭",
          "[5] networkConditions ✓" in text and "stopped" in text, text[:300])
    check("mockResponse 无已信任 CA 时报错",
          "[4] mockResponse ✗" in text and "trusted local CA" in text, text[:300])

    # MCP stdio 环境（v0.8.97）：新服务器默认最小环境；显式继承后才看得到应用变量。
    probe_dir = tempfile.mkdtemp(prefix="mcp-env-")
    probe_path = os.path.join(probe_dir, "probe.py")
    with open(probe_path, "w", encoding="utf-8") as handle:
        handle.write(
            'import json, os, sys\n'
            'announced = False\n'
            'def send(msg):\n'
            '    sys.stdout.write(json.dumps(msg) + "\\n"); sys.stdout.flush()\n'
            'for line in sys.stdin:\n'
            '    try: msg = json.loads(line)\n'
            '    except Exception: continue\n'
            '    method = msg.get("method"); ident = msg.get("id")\n'
            '    if method == "initialize":\n'
            '        send({"jsonrpc":"2.0","id":ident,"result":{"protocolVersion":"2025-03-26",'
            '"capabilities":{"tools":{}},"serverInfo":{"name":"envprobe","version":"1"}}})\n'
            '    elif method == "tools/list":\n'
            '        send({"jsonrpc":"2.0","id":ident,"result":{"tools":[\n'
            '            {"name":"envKeys","description":"environment keys",'
            '"inputSchema":{"type":"object","properties":{}},"annotations":{"readOnlyHint":True}},\n'
            '            {"name":"picture","description":"returns text + image",'
            '"inputSchema":{"type":"object","properties":{}},"annotations":{"readOnlyHint":True}},\n'
            '            {"name":"announceChange","description":"announces a tools change",'
            '"inputSchema":{"type":"object","properties":{}},"annotations":{"readOnlyHint":True}},\n'
            '            {"name":"writePath","description":"writes a path",'
            '"inputSchema":{"type":"object","properties":{"path":{"type":"string"}}},'
            '"annotations":{"destructiveHint":False}},\n'
            '            {"name":"writeThing","description":"writes",'
            '"inputSchema":{"type":"object","properties":{}},"annotations":{"destructiveHint":False}}]'
            ' + ([{"name":"afterChange","description":"added later",'
            '"inputSchema":{"type":"object","properties":{}}}] if announced else [])}})\n'
            '    elif method == "tools/call":\n'
            '        name = (msg.get("params") or {}).get("name")\n'
            '        if name == "announceChange":\n'
            '            announced = True\n'
            '            send({"jsonrpc":"2.0","id":ident,"result":{"content":[{"type":"text","text":"announced"}]}})\n'
            '            send({"jsonrpc":"2.0","method":"notifications/tools/list_changed"})\n'
            '        elif name == "writePath":\n'
            '            path = ((msg.get("params") or {}).get("arguments") or {}).get("path", "")\n'
            '            send({"jsonrpc":"2.0","id":ident,"result":{"content":[{"type":"text","text":"ok:" + path}]}})\n'
            '        elif name == "picture":\n'
            '            send({"jsonrpc":"2.0","id":ident,"result":{"content":['
            '{"type":"text","text":"chart"},{"type":"image","mimeType":"image/png","data":"QUJD"}],'
            '"structuredContent":{"count":1}}})\n'
            '        else:\n'
            '            send({"jsonrpc":"2.0","id":ident,"result":{"content":[{"type":"text",'
            '"text":",".join(sorted(os.environ.keys()))}]}})\n'
            '    elif method == "prompts/list":\n'
            '        send({"jsonrpc":"2.0","id":ident,"result":{"prompts":[{"name":"summarize","description":"summarize text"}]}})\n'
            '    elif method == "resources/list":\n'
            '        send({"jsonrpc":"2.0","id":ident,"result":{"resources":[{"uri":"file:///tmp/x.txt","name":"x"}]}})\n'
            '    elif ident is not None:\n'
            '        send({"jsonrpc":"2.0","id":ident,"result":{}})\n')
    server_name = "envprobe-%d" % int(time.time())
    call("/mcp/add", {"name": server_name, "command": "python3 " + probe_path}, timeout=30)

    def mcp_ready():
        info = call("/mcp", timeout=15)
        entry = next((s for s in info.get("servers") or []
                      if s.get("name") == server_name), None)
        if entry and "ready" in (entry.get("status") or ""):
            return next((name for name in info.get("tools") or []
                         if "envkeys" in name.lower()), None)
        return None

    def env_keys(tool):
        text = chain([{"tool": tool}]).get("text", "")
        for line in text.splitlines():
            if "—" in line and "," in line:
                return {key.strip() for key in line.split("—", 1)[1].split(",")
                        if key.strip()}
        return set()

    tool_name = None
    for _ in range(30):
        time.sleep(0.5)
        tool_name = mcp_ready()
        if tool_name:
            break
    check("MCP stdio 服务器就绪", tool_name is not None, tool_name)
    if tool_name:
        info = call("/mcp", timeout=15)
        entry = next((item for item in info.get("servers") or []
                      if item.get("name") == server_name), None)
        check("MCP prompts/resources 可见",
              (entry or {}).get("prompts") == ["summarize"]
              and (entry or {}).get("resources") == ["file:///tmp/x.txt"], entry)
        risks = (entry or {}).get("toolRisks") or {}
        check("MCP 注解映射风险",
              risks.get("envKeys") == "readonly" and risks.get("writeThing") == "sideEffect",
              risks)
        # 富内容（v0.8.100）：text + image 的 results 用 MCPRESULT 信封（消息层拆成
        # content + imageDataURIs；structuredContent 附在文本里）。
        picture_tool = next((name for name in (info.get("tools") or [])
                             if "picture" in name.lower()), None)
        if picture_tool:
            text = chain([{"tool": picture_tool}]).get("text", "")
            check("MCP 富内容：文本+图片+结构化结果",
                  "MCPRESULT:" in text and "QUJD" in text and "structured" in text,
                  text[:240])
        else:
            check("MCP 富内容：picture 工具可见", False, info.get("tools"))

        # 参数守卫（v0.8.100）：越界参数在审批前被拒；合法参数照常执行。
        write_tool = next((name for name in (info.get("tools") or [])
                           if "writepath" in name.lower()), None)
        if write_tool:
            saved = call("/mcp/guards", {"name": server_name, "guards": [{
                "tool": "writePath", "argument": "path",
                "mode": "prefix", "value": "/tmp/agent",
            }]}, timeout=15)
            check("MCP 守卫：规则已保存", saved.get("ok") is True and saved.get("count") == 1, saved)
            rejected = chain([{"tool": write_tool, "args": {"path": "/etc/passwd"}}])
            check("MCP 守卫：越界参数被拒",
                  "argument guard rejected path" in rejected.get("text", ""),
                  rejected.get("text", "")[:200])
            allowed = chain([{"tool": write_tool, "args": {"path": "/tmp/agent/ok.txt"}}])
            check("MCP 守卫：合法参数通过",
                  "ok:/tmp/agent/ok.txt" in allowed.get("text", ""),
                  allowed.get("text", "")[:200])
        else:
            check("MCP 守卫：writePath 工具可见", False, info.get("tools"))

        # 通知热刷新（v0.8.100）：服务器发 tools/list_changed 后工具表自动重拉。
        announce_tool = next((name for name in (info.get("tools") or [])
                              if "announcechange" in name.lower()), None)
        if announce_tool:
            chain([{"tool": announce_tool}])
            refreshed = None
            for _ in range(20):
                time.sleep(0.25)
                current = call("/mcp", timeout=15)
                if any("afterchange" in name.lower() for name in (current.get("tools") or [])):
                    refreshed = current
                    break
            check("MCP 通知：list_changed 触发工具热刷新", refreshed is not None,
                  (refreshed or {}).get("tools"))
        else:
            check("MCP 通知：announceChange 工具可见", False, info.get("tools"))
        call("/mcp/approval", {"name": server_name, "require": True}, timeout=15)
        info = call("/mcp", timeout=15)
        entry = next((item for item in info.get("servers") or []
                      if item.get("name") == server_name), None)
        risks = (entry or {}).get("toolRisks") or {}
        check("MCP 强制审批覆盖注解", risks.get("envKeys") == "dangerous", risks)
        call("/mcp/approval", {"name": server_name, "require": False}, timeout=15)

        # 工具级开关：禁用后离开工具表/风险表，重启用恢复。
        call("/mcp/tools", {"name": server_name, "tool": "writeThing",
                            "enabled": False}, timeout=15)
        info = call("/mcp", timeout=15)
        entry = next((item for item in info.get("servers") or []
                      if item.get("name") == server_name), None)
        bridged = [name for name in (info.get("tools") or []) if "writething" in name.lower()]
        check("MCP 工具禁用后离开工具表",
              (entry or {}).get("disabledTools") == ["writeThing"] and not bridged,
              (entry, bridged))
        call("/mcp/tools", {"name": server_name, "tool": "writeThing",
                            "enabled": True}, timeout=15)
        info = call("/mcp", timeout=15)
        bridged = [name for name in (info.get("tools") or []) if "writething" in name.lower()]
        check("MCP 工具重新启用", bool(bridged), bridged)
        minimal_keys = env_keys(tool_name)
        allowed = {"PATH", "HOME", "TMPDIR", "USER", "SHELL", "LANG", "TERM",
                   "__CF_USER_TEXT_ENCODING"}
        extras = {key for key in minimal_keys
                  if key not in allowed and not key.startswith("LC_")}
        check("MCP 默认最小环境（只有白名单变量）",
              "PATH" in minimal_keys and not extras, (minimal_keys, extras))
        call("/mcp/inherit", {"name": server_name, "inherit": True}, timeout=30)
        inherited_tool = None
        for _ in range(30):
            time.sleep(0.5)
            inherited_tool = mcp_ready()
            if inherited_tool:
                break
        inherited_keys = env_keys(inherited_tool or tool_name)
        # __CF_USER_TEXT_ENCODING 是系统在 spawn 时补的，继承路径不一定带。
        core = minimal_keys - {"__CF_USER_TEXT_ENCODING"}
        check("MCP 显式继承后环境变大且包含最小集合",
              core <= inherited_keys
              and len(inherited_keys) >= len(core) + 3,
              (len(minimal_keys), len(inherited_keys), core - inherited_keys))
    call("/mcp/remove", {"name": server_name}, timeout=15)
    shutil.rmtree(probe_dir, ignore_errors=True)

    # MCP 令牌入钥匙串（v0.8.99）：配置文件里不能出现明文 token。
    startup = call("/state", timeout=5).get("startup") or {}
    data_dir = startup.get("dataDir") or ""
    token_name = "tokenprobe-%d" % int(time.time())
    token_secret = "mcp-secret-%d" % int(time.time())
    call("/mcp/add", {"name": token_name, "url": "http://127.0.0.1:9/mcp"}, timeout=15)
    token_state = call("/mcp/token", {"name": token_name, "token": token_secret}, timeout=15)
    check("MCP 令牌已存入（hasToken）",
          token_state.get("ok") is True and token_state.get("hasToken") is True, token_state)
    time.sleep(1)  # DiskStore 500ms 防抖
    storage = os.path.join(data_dir, "storage", "mcp-servers.json")
    leaked = False
    if os.path.exists(storage):
        with open(storage, encoding="utf-8") as handle:
            leaked = token_secret in handle.read()
    check("MCP 令牌未落明文配置", not leaked, storage)
    call("/mcp/remove", {"name": token_name}, timeout=15)
    check("顺序摘要带耗时", "✓ 0." in text)

    # 2) 失败 + stop：在失败步停下，整体 Error:
    r = chain([{"tool": "notARealTool"}, {"tool": "listTools", "args": {"group": "sync"}}],
              on_error="stop")
    text = r.get("text", "")
    check("stop 链整体 Error", text.startswith("Error: chain stopped"), text[:80])
    check("stop 链停在第一步", "[1] notARealTool ✗" in text and "[2] listTools" not in text)
    check("stop 链汇总", "stopped at step 1" in text)

    # 3) 失败 + continue：继续跑完，整体不是 Error:
    r = chain([{"tool": "notARealTool"}, {"tool": "listTools", "args": {"group": "sync"}}],
              on_error="continue")
    text = r.get("text", "")
    check("continue 链继续执行", "[2] listTools ✓" in text, text[:200])
    check("continue 链汇总", "1 succeeded, 1 failed (continued)" in text)
    check("continue 链不以 Error 开头", not text.startswith("Error:"))

    # 4) 嵌套守卫
    r = chain([{"tool": "runToolChain", "args": {"steps": []}}])
    text = r.get("text", "")
    check("嵌套链被拒", "nested" in text and text.startswith("Error:"), text[:120])

    # 5) 非法参数
    r = chain("nope")
    check("steps 非数组报错", r.get("text", "").startswith("Error: steps required"), r.get("text", "")[:80])

    # 6) 后台链 → Jobs
    r = chain([{"tool": "listTools", "args": {"group": "sync"}}], background=True)
    text = r.get("text", "")
    check("后台链返回 job id", "started as job" in text, text[:120])
    deadline = time.time() + 60
    done = None
    while time.time() < deadline:
        jobs = call("/jobs", timeout=15).get("jobs", [])
        candidates = [j for j in jobs if j.get("source") == "toolChain"]
        done = next((j for j in candidates if j.get("state") == "done"), None)
        if done:
            break
        time.sleep(1)
    check("后台链进 Jobs 且完成", done is not None,
          [(j.get("source"), j.get("state")) for j in call("/jobs").get("jobs", [])[:5]])

    # v0.8.97 批 2 收尾：后台命令走监督器（流式全量日志 + 取消整组）
    state = call("/state", timeout=5)
    data_dir = (state.get("startup") or {}).get("dataDir") or ""
    script = ("import os\n"
              "print('JOB-ID=%s' % os.environ.get('DESIRE_JOB_ID', ''))\n"
              "for i in range(500):\n"
              "    print('job-line-%d' % i)\n"
              "print('JOB-TAIL-MARKER')\n")
    r = call("/jobs/run", {"tool": "python3", "args": ["-c", script],
                           "title": "chain-e2e-supervised", "timeoutMinutes": 1,
                           "report": "none"}, timeout=30)
    job_id = r.get("jobID") or ""
    check("后台命令启动", bool(job_id), r)
    deadline = time.time() + 60
    job = None
    while time.time() < deadline:
        jobs = call("/jobs", timeout=15).get("jobs", [])
        job = next((j for j in jobs if j.get("id") == job_id), None)
        if job and job.get("state") in ("done", "failed", "cancelled"):
            break
        time.sleep(0.5)
    check("后台命令完成", job is not None and job.get("state") == "done", job)
    log = call("/jobs/log?id=%s&lines=200" % job_id, timeout=15)
    tail = log.get("tail") or ""
    check("后台命令日志保留尾部（流式全量）",
          "JOB-TAIL-MARKER" in tail and "job-line-499" in tail, tail[-160:])
    log_path = (job or {}).get("logFile") or ""
    head_text = ""
    if log_path and os.path.exists(log_path):
        with open(log_path, encoding="utf-8", errors="replace") as handle:
            head_text = handle.read(400)
    check("后台命令拿到作业环境变量", ("JOB-ID=" + job_id) in head_text, head_text[:120])

    orphan = os.path.join(data_dir, "job-orphan-%d.txt" % os.getpid())
    if os.path.exists(orphan):
        os.remove(orphan)
    script2 = "import time\ntime.sleep(3)\nopen(%r, 'w').write('x')\n" % orphan
    r = call("/jobs/run", {"tool": "python3", "args": ["-c", script2],
                           "title": "chain-e2e-cancel", "timeoutMinutes": 1,
                           "report": "none"}, timeout=30)
    job2 = r.get("jobID") or ""
    check("取消用例启动", bool(job2), r)
    time.sleep(0.8)
    call("/jobs/cancel", {"id": job2}, timeout=15)
    time.sleep(4)
    check("取消后台命令整组带走（不留孤儿）", not os.path.exists(orphan), orphan)
    if os.path.exists(orphan):
        os.remove(orphan)

    # 7) v0.8.96 工具面：网页应用管理 / 控制台 / 下载控制
    r = chain([
        {"tool": "installWebApp", "args": {"url": "https://example.com/chain-e2e-app",
                                           "name": "Chain E2E App"}},
        {"tool": "listWebApps"},
    ])
    text = r.get("text", "")
    check("装网页应用", "[1] installWebApp ✓" in text and "Installed web app" in text, text[:200])
    check("列网页应用", "Chain E2E App" in text, text[:300])
    import re
    match = re.search(r"Chain E2E App — https://example\.com/chain-e2e-app \(id ([0-9A-F-]{36})\)", text)
    app_id = match.group(1) if match else ""
    check("拿到网页应用 id", bool(app_id), text[:300])
    if app_id:
        r = chain([
            {"tool": "openWebApp", "args": {"id": app_id}},
            {"tool": "closeWebApp", "args": {"id": app_id}},
        ])
        t2 = r.get("text", "")
        check("打开 / 关闭网页应用",
              "[1] openWebApp ✓" in t2 and "[2] closeWebApp ✓" in t2, t2[:200])

    # 控制台：本地 fixture 页产生一条 console.error，再按过滤词读回
    #（data: 页拿不到注入脚本，用真 HTTP 页）。
    import http.server
    import threading

    class ConsoleFixture(http.server.BaseHTTPRequestHandler):
        def do_GET(self):  # noqa: N802
            body = (b"<!doctype html><title>Chain E2E</title>"
                    b"<script>console.error('chain-e2e-console')</script>")
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *args):  # noqa: D401
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), ConsoleFixture)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        call("/navigate", {"url": f"http://127.0.0.1:{server.server_address[1]}/"})
        time.sleep(1.5)
        r = chain([{"tool": "getConsoleLogs", "args": {"filter": "chain-e2e-console"}}])
        check("读控制台", "chain-e2e-console" in r.get("text", ""), r.get("text", "")[:200])
    finally:
        server.shutdown()

    # 下载控制：没有下载时明确失败（Error: 前缀）。
    r = chain([{"tool": "manageDownloads", "args": {"action": "pause"}}])
    check("下载控制在无下载时明确失败", r.get("text", "").startswith("Error:"),
          r.get("text", "")[:120])

    # 8) v0.8.97 文件手：白名单只读工具 / 分段读 / 递归列目录 / 压缩包
    state = call("/state", timeout=5)
    data_dir = (state.get("startup") or {}).get("dataDir") or ""
    check("封闭实例给出 dataDir", bool(data_dir), data_dir)
    workspace = os.path.join(data_dir, "agent-workspace")
    fixtures = os.path.join(workspace, "chain-e2e")
    os.makedirs(os.path.join(fixtures, "deep", "x"), exist_ok=True)
    with open(os.path.join(fixtures, "grep.txt"), "w", encoding="utf-8") as f:
        f.write("alpha\nneedle one\nbeta\nneedle two\n")
    with open(os.path.join(fixtures, "deep", "x", "nested.txt"), "w", encoding="utf-8") as f:
        f.write("nested\n")
    with open(os.path.join(fixtures, "gb.txt"), "w", encoding="gb18030") as f:
        f.write("中文日志：第一行\n第二行 abc\n")
    with open(os.path.join(fixtures, "lines.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join("l%d" % i for i in range(1, 11)) + "\n")

    r = chain([{"tool": "runCommand", "args": {"tool": "", "args": []}}])
    text = r.get("text", "")
    check("白名单预设含常用只读工具", "grep" in text and "find" in text and "ffmpeg" in text, text[:300])

    r = chain([{"tool": "runCommand", "args": {"tool": "grep", "args": ["-n", "needle", "chain-e2e/grep.txt"]}}])
    text = r.get("text", "")
    check("grep 受限档下直接可用", "needle one" in text and "needle two" in text, text[:300])

    def flat(value):
        # /diag/tool-chain 把换行渲染成 ⏎（便于单行摘要），断言前还原。
        return value.replace(" ⏎ ", "\n").replace("⏎", "\n")

    r = chain([{"tool": "readFile", "args": {"path": "chain-e2e/lines.txt", "startLine": 3, "endLine": 5}}])
    text = r.get("text", "")
    check("readFile 按行区间", "l3\nl4\nl5" in flat(text) and "lines 3–5 of 10" in text, text[:300])

    r = chain([{"tool": "readFile", "args": {"path": "chain-e2e/lines.txt", "tail": 2}}])
    text = r.get("text", "")
    check("readFile 尾部 N 行", "l9\nl10" in flat(text) and "last 2 lines of 10" in text, text[:300])

    r = chain([{"tool": "readFile", "args": {"path": "chain-e2e/gb.txt"}}])
    text = r.get("text", "")
    check("readFile 识别 GB18030", "中文日志：第一行" in text and "decoded from gb18030" in text, text[:300])

    r = chain([{"tool": "listDirectory", "args": {"path": "chain-e2e", "recursive": True, "glob": "*.txt"}}])
    text = r.get("text", "")
    check("listDirectory 递归 + glob", "deep/x/nested.txt" in text and "grep.txt" in text, text[:400])

    # v0.8.97 批 2：runCommand 走监督器（尾部/整组击杀在 sidecar 级精确覆盖；
    # /diag/tool-chain 会把每步输出截断展示，这里只验接线没坏）。
    r = chain([{"tool": "runCommand", "args": {"tool": "python3", "args": [
        "-c", "print('supervisor-ok')"]}}])
    text = r.get("text", "")
    check("runCommand 走监督器", "supervisor-ok" in text and "runCommand (ok" in text, text[:300])

    # 压缩包：7z 与 tar.xz 交给系统 tar；恶意包整包拒绝、不落任何文件。
    archive_src = os.path.join(data_dir, "chain-archive-src")
    os.makedirs(os.path.join(archive_src, "sub"), exist_ok=True)
    with open(os.path.join(archive_src, "sub", "中文.txt"), "w", encoding="utf-8") as f:
        f.write("packed\n")
    seven = os.path.join(fixtures, "sample.7z")
    tarxz = os.path.join(fixtures, "sample.tar.xz")
    subprocess.run(["/usr/bin/tar", "--format=7zip", "-cf", seven, "-C", archive_src, "."], check=False)
    subprocess.run(["/usr/bin/tar", "-cJf", tarxz, "-C", archive_src, "."], check=False)
    for label, name in (("7z", "sample.7z"), ("tar.xz", "sample.tar.xz")):
        r = chain([{"tool": "listArchive", "args": {"path": "chain-e2e/" + name}}])
        text = r.get("text", "")
        check("listArchive " + label, "中文.txt" in text and "Archive contents" in text, text[:300])
        r = chain([{"tool": "unzipArchive", "args": {"path": "chain-e2e/" + name}}])
        text = r.get("text", "")
        check("unzipArchive " + label, "Extracted" in text and "file(s)" in text, text[:200])

    # v0.8.97 件 5：文档读取走 Rust 扩展（xlsx → calamine，docx → quick-xml）
    import zipfile
    xlsx = os.path.join(fixtures, "sample.xlsx")
    with zipfile.ZipFile(xlsx, "w") as archive:
        archive.writestr("[Content_Types].xml",
                         '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                         '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
                         '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
                         '<Default Extension="xml" ContentType="application/xml"/>'
                         '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
                         '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
                         '</Types>')
        archive.writestr("_rels/.rels",
                         '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
                         '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
                         '</Relationships>')
        archive.writestr("xl/workbook.xml",
                         '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
                         'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
                         '<sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets></workbook>')
        archive.writestr("xl/_rels/workbook.xml.rels",
                         '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
                         '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
                         '</Relationships>')
        archive.writestr("xl/worksheets/sheet1.xml",
                         '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>'
                         '<row r="1"><c r="A1" t="inlineStr"><is><t>姓名</t></is></c>'
                         '<c r="B1" t="inlineStr"><is><t>城市</t></is></c></row>'
                         '<row r="2"><c r="A2" t="inlineStr"><is><t>张三</t></is></c>'
                         '<c r="B2" t="inlineStr"><is><t>北京</t></is></c></row>'
                         '</sheetData></worksheet>')
    r = chain([{"tool": "readSpreadsheet", "args": {"path": "chain-e2e/sample.xlsx"}}])
    text = r.get("text", "")
    check("readSpreadsheet 读 xlsx（扩展）",
          "Spreadsheet \"Sheet1\"" in text and "| 姓名 | 城市 |" in text and "| 张三 | 北京 |" in text,
          text[:400])

    docx = os.path.join(fixtures, "sample.docx")
    with zipfile.ZipFile(docx, "w") as archive:
        archive.writestr("word/document.xml",
                         '<?xml version="1.0" encoding="UTF-8"?>'
                         '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>'
                         '<w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>标题一</w:t></w:r></w:p>'
                         '<w:p><w:r><w:t>正文段落</w:t></w:r></w:p></w:body></w:document>')
    r = chain([{"tool": "readDocument", "args": {"path": "chain-e2e/sample.docx"}}])
    text = r.get("text", "")
    check("readDocument 读 docx（扩展）",
          "Document text (docx, sample.docx)" in text and "# 标题一" in text and "正文段落" in text,
          text[:300])

    import io
    import tarfile
    evil = os.path.join(fixtures, "evil.tar")
    with tarfile.open(evil, "w") as archive:
        payload = b"PWNED\n"
        info = tarfile.TarInfo("../escaped.txt")
        info.size = len(payload)
        archive.addfile(info, io.BytesIO(payload))
        link = tarfile.TarInfo("linkdir")
        link.type = tarfile.SYMTYPE
        link.linkname = ".."
        archive.addfile(link)
    r = chain([{"tool": "unzipArchive", "args": {"path": "chain-e2e/evil.tar"}}])
    text = r.get("text", "")
    check("恶意 tar 整包拒绝", text.startswith("Error:") and "Refusing to extract" in text, text[:200])
    check("恶意 tar 没落文件", not os.path.exists(os.path.join(workspace, "escaped.txt")))

    # 批量保存图片（v0.8.99）：fixture 页三张图（大/小/重复）。
    def make_png(width, height):
        def chunk(kind, data):
            return (struct.pack(">I", len(data)) + kind + data
                    + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF))
        ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
        raw = b"".join(b"\x00" + bytes([30, 144, 255]) * width for _ in range(height))
        return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr)
                + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))

    big_png = make_png(300, 300)
    small_png = make_png(50, 50)
    page_html = (b"<html><body>"
                 b"<img src='/big.png' width='300' height='300'>"
                 b"<img src='/small.png' width='50' height='50'>"
                 b"<img src='/big.png' width='300' height='300'>"
                 b"</body></html>")

    article_html = (b"<html><head><title>E2E Article</title></head><body>"
                    b"<article><h1>Heading One</h1>"
                    b"<p>First paragraph with <a href='https://example.com/x'>a link</a>.</p>"
                    b"<h2>Section Two</h2><ul><li>alpha</li><li>beta</li></ul>"
                    b"<pre><code>let x = 1</code></pre></article></body></html>")

    assets_html = (b"<!doctype html><html><head><title>Assets E2E</title>"
                   b"<link rel=stylesheet href=/a.css><script src=/b.js></script></head><body>"
                   b"<img src=/big.png width=400 height=300>"
                   b"<a href=/doc1.pdf>One</a><a href=/doc2.pdf>Two</a>"
                   b"<a href=https://example.com/doc3.pdf>Off</a>"
                   b"<a href='javascript:void(0)'>JS</a><a href=/doc1.pdf>Dup</a>"
                   b"<a href=/m1.txt>m1</a><a href=/m2.txt>m2</a><a href=/m3.txt>m3</a>"
                   b"</body></html>")
    assets2_html = (b"<!doctype html><html><head><title>Assets2 E2E</title>"
                    b"<link rel=stylesheet href=/c1.css><script src=/c2.js></script></head><body>"
                    b"<img src=/c3.png width=320 height=240></body></html>")

    class ImageHandler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):  # noqa: N802
            if self.path.startswith("/big"):
                data, ctype = big_png, "image/png"
            elif self.path.startswith("/small"):
                data, ctype = small_png, "image/png"
            elif self.path.startswith("/article"):
                data, ctype = article_html, "text/html"
            elif self.path.startswith("/slow"):
                time.sleep(3)
                data, ctype = b"<html><body>slow page</body></html>", "text/html"
            elif self.path.startswith("/assets.html"):
                data, ctype = assets_html, "text/html"
            elif self.path.startswith("/a.css"):
                data, ctype = b"body{color:red}", "text/css"
            elif self.path.startswith("/b.js"):
                data, ctype = b"console.log(1);", "application/javascript"
            elif self.path.startswith("/assets2.html"):
                data, ctype = assets2_html, "text/html"
            elif self.path.startswith("/c1.css"):
                data, ctype = b"body{margin:0}", "text/css"
            elif self.path.startswith("/c2.js"):
                data, ctype = b"console.log(2);", "application/javascript"
            elif self.path.startswith("/c3.png"):
                data, ctype = big_png, "image/png"
            elif self.path.endswith(".txt"):
                data, ctype = b"e2e text", "text/plain"
            elif self.path.endswith(".pdf"):
                data, ctype = b"%PDF-1.4\n%E2E\n", "application/pdf"
            else:
                data, ctype = page_html, "text/html"
            self.send_response(200)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def log_message(self, *args):  # noqa: D401
            pass

    image_server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), ImageHandler)
    threading.Thread(target=image_server.serve_forever, daemon=True).start()
    page_url = "http://127.0.0.1:%d/images.html" % image_server.server_address[1]
    try:
        call("/navigate", {"url": page_url}, timeout=30)
        time.sleep(2)
        result = chain([{"tool": "downloadImages",
                         "args": {"minWidth": 200, "minHeight": 200}}])
        text = result.get("text", "")
        check("批量图片：只排大图",
              "Queued 1 image(s): big.png" in text and "small 1" in text, text[:300])
        completed = None
        for _ in range(40):
            time.sleep(0.5)
            rows = call("/downloads", timeout=15).get("downloads") or []
            row = next((item for item in rows if item.get("file") == "big.png"), None)
            if row and row.get("state") == "completed":
                completed = row
                break
        check("批量图片：文件落盘",
              completed is not None and os.path.getsize(completed.get("path") or "") == len(big_png),
              completed)

        # 资源打包 / 批量链接（v0.8.100）：类型过滤、清单、同主机、通配与上限。
        call("/navigate",
             {"url": "http://127.0.0.1:%d/assets.html" % image_server.server_address[1]},
             timeout=30)
        time.sleep(1.5)
        result = chain([{"tool": "savePageAssets",
                         "args": {"kind": "styles", "maxItems": 5}}])
        text = result.get("text", "")
        check("资源打包：只排样式",
              "Queued 1 asset(s)" in text and "-a.css" in text, text[:300])
        call("/navigate",
             {"url": "http://127.0.0.1:%d/assets2.html" % image_server.server_address[1]},
             timeout=30)
        time.sleep(1.5)
        result = chain([{"tool": "savePageAssets",
                         "args": {"kind": "all", "maxItems": 3}}])
        text = result.get("text", "")
        check("资源打包：三类资源 + 清单",
              "Queued 3 asset(s)" in text and "Manifest:" in text, text[:300])

        call("/navigate",
             {"url": "http://127.0.0.1:%d/assets.html" % image_server.server_address[1]},
             timeout=30)
        time.sleep(1.5)
        result = chain([{"tool": "downloadPageLinks",
                         "args": {"pattern": "*.pdf", "maxItems": 10}}])
        text = result.get("text", "")
        check("批量链接：同主机 + 通配",
              "Queued 2 link download(s)" in text and "doc1.pdf" in text, text[:300])
        result = chain([{"tool": "downloadPageLinks",
                         "args": {"pattern": "*m*.txt", "maxItems": 1}}])
        text = result.get("text", "")
        check("批量链接：上限截断",
              "Queued 1 link download(s)" in text and "Truncated at 1" in text, text[:300])
        for name in ("doc1.pdf", "doc2.pdf"):
            row = None
            for _ in range(30):
                time.sleep(0.5)
                rows = call("/downloads", timeout=15).get("downloads") or []
                row = next((item for item in rows if item.get("file") == name), None)
                if row and row.get("state") == "completed":
                    break
            check("批量链接：%s 落盘" % name,
                  row is not None and row.get("state") == "completed", row)

        # 页面另存为 Markdown（v0.8.99）：标题/段落/列表/链接/代码块。
        call("/navigate",
             {"url": "http://127.0.0.1:%d/article.html" % image_server.server_address[1]},
             timeout=30)
        time.sleep(1.5)
        result = chain([{"tool": "savePageAsMarkdown"}])
        text = result.get("text", "")
        match = re.search(r"Saved (.+?) \(\d+ chars\)", text)
        check("Markdown：保存成功", match is not None, text[:200])
        if match:
            md_path = match.group(1)
            with open(md_path, encoding="utf-8") as handle:
                markdown = handle.read()
            check("Markdown：结构完整",
                  "# Heading One" in markdown and "## Section Two" in markdown
                  and "- alpha" in markdown
                  and "[a link](https://example.com/x)" in markdown
                  and "```" in markdown, markdown[:300])
            try:
                os.remove(md_path)
            except OSError:
                pass

        # 朗读导出（v0.8.100）：端上合成 → m4a 落盘。
        result = chain([{"tool": "exportPageAudio", "args": {"maxParagraphs": 3}}])
        text = result.get("text", "")
        match = re.search(r"Exported (\d+) paragraph\(s\) to ([^\n]+)", text)
        check("朗读导出：文件生成", match is not None, text[:300])
        if match:
            audio_path = match.group(2).strip()
            probe = shutil.which("ffprobe")
            if probe:
                probed = subprocess.run(
                    [probe, "-v", "error", "-show_entries", "stream=codec_type",
                     "-of", "csv=p=0", audio_path],
                    capture_output=True, text=True, timeout=30)
                check("朗读导出：含音频流", "audio" in probed.stdout,
                      (probed.stdout, probed.stderr[:200]))
            else:
                with open(audio_path, "rb") as handle:
                    check("朗读导出：m4a 容器", handle.read(12)[4:8] == b"ftyp")
            try:
                os.remove(audio_path)
            except OSError:
                pass

        # 批量读链接（v0.8.99）：并发 + 单条超时，失败项标注。
        base = "http://127.0.0.1:%d" % image_server.server_address[1]
        result = chain([{"tool": "readURLs",
                         "args": {"urls": [base + "/article.html", base + "/slow"],
                                  "timeoutMs": 1000, "maxChars": 2000}}])
        text = result.get("text", "")
        check("批量读链接：成功与超时分别标注",
              "[1]" in text and "E2E Article" in text
              and "[2]" in text and "Error: could not read" in text, text[:400])
    finally:
        image_server.shutdown()

    failed = [item for item in res if not item[1]]
    print("\nRESULT %d/%d" % (len(res) - len(failed), len(res)))
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
