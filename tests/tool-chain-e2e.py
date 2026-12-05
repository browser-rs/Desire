#!/usr/bin/env python3
"""工具链 E2E（v0.8.51 批 2）：顺序执行、失败语义、嵌套守卫、后台 Jobs。

前置：应用以 --automation 运行（Debug 构建；/diag/tool-chain 仅 DEBUG）。
全部步骤只读（listTools / getPageTitle），不碰用户数据。
用法：python3 tests/tool-chain-e2e.py
"""
import json
import os
import sys
import time
import urllib.request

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

    failed = [item for item in res if not item[1]]
    print("\nRESULT %d/%d" % (len(res) - len(failed), len(res)))
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
