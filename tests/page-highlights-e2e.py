#!/usr/bin/env python3
"""网页高亮补全 E2E（v0.9.19 ③-2）。

夹具页有跨节点文本（alpha <b>beta</b> gamma）与两个相同段落（repeat me）。
覆盖：跨节点加高亮 → 记录锚点/备注 → 摘录库出现 webHighlight → 重载后恢复 →
右键菜单出现并可删除（DOM + 记录同时清）→ 歧义 quote 不标 → prefix 消歧定位到
正确段落。

用法：python3 tests/page-highlights-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import functools
import http.server
import json
import pathlib
import shutil
import sys
import tempfile
import threading
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
PORT = 8881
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


def execute(js):
    return call("POST", "/execute", {"js": js}).get("result")


def wait_ready(timeout=20):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if str(execute("document.readyState")) == "complete":
            return True
        time.sleep(0.25)
    return False


def annotations():
    return call("GET", "/annotations").get("highlights") or []


def excerpts():
    return call("GET", "/excerpts?limit=100").get("excerpts") or []


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-highlights-"))
    (folder / "index.html").write_text(
        "<!doctype html><html><head><title>Highlights Fixture</title></head><body>"
        "<p id=\"p1\">alpha <b>beta</b> gamma</p>"
        "<p id=\"p2\">repeat me</p>"
        "<p id=\"p3\">repeat me</p>"
        "<p id=\"p4\">tail text</p>"
        "</body></html>", encoding="utf-8")
    handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(folder))
    server = http.server.ThreadingHTTPServer(("127.0.0.1", PORT), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = f"http://127.0.0.1:{PORT}/index.html"
    try:
        call("POST", "/new-tab", {"url": url})
        ok("夹具页就绪", wait_ready())
        # readyState complete 早于应用 didFinish 的脚本注入/恢复；等注入稳定再
        # 用桥加高亮，否则调用会落到还没装 dom-tools 的世界、由恢复路径补出
        # 一个没有上下文的 mark。
        time.sleep(1.2)

        added = call("POST", "/annotations", {
            "text": "alpha beta gamma", "colorIndex": 1, "note": "anchor note"})
        ok("跨节点加高亮", added.get("ok") is True and added.get("id"), str(added)[:240])
        highlight_id = added.get("id")
        time.sleep(0.6)

        listed = annotations()
        ok("记录带颜色/备注", len(listed) == 1 and listed[0].get("colorIndex") == 1
           and listed[0].get("note") == "anchor note", str(listed)[:300])
        # 锚点由页面 JS 异步回传（独立 message handler），冷实例上可能晚于
        # DOM 包裹——轮询到上下文出现为止，不把调度延迟当产品失败。
        deadline = time.time() + 3
        while time.time() < deadline:
            listed = annotations()
            if listed and (listed[0].get("prefix") or listed[0].get("suffix")):
                break
            time.sleep(0.2)
        ok("锚点上下文已回传", bool(listed and (listed[0].get("prefix") or listed[0].get("suffix"))),
           str(listed)[:300])

        marks = execute("document.querySelectorAll('mark[data-desire-hl-id]').length")
        text = execute("(document.querySelector('mark[data-desire-hl-id]')||{}).textContent||''")
        color = execute("(document.querySelector('mark[data-desire-hl-id]')||{}).getAttribute"
                        "&&document.querySelector('mark[data-desire-hl-id]').getAttribute('data-desire-hl')")
        ok("页面出现跨节点 mark", str(marks) == "1" and "alpha beta gamma" in str(text),
           f"{marks} / {text}")
        ok("颜色属性正确", str(color) == "1", str(color))

        found = [e for e in excerpts() if e.get("kind") == "webHighlight"
                 and e.get("content") == "alpha beta gamma"]
        ok("高亮进入摘录库", len(found) == 1, str(excerpts())[:300])

        call("POST", "/navigate", {"url": url})
        ok("重载就绪", wait_ready())
        time.sleep(1.0)
        restored = execute("document.querySelectorAll('mark[data-desire-hl-id]').length")
        restored_text = execute("(document.querySelector('mark[data-desire-hl-id]')||{}).textContent||''")
        ok("重载后按上下文恢复", str(restored) == "1" and "alpha beta gamma" in str(restored_text),
           f"{restored} / {restored_text}")

        menu = execute("(function(){var m=document.querySelector('mark[data-desire-hl-id]');"
                       "m.dispatchEvent(new MouseEvent('contextmenu',{bubbles:true,clientX:60,clientY:60}));"
                       "return !!document.getElementById('__desire_hl_menu');})()")
        ok("右键菜单出现", menu is True or str(menu) == "true", str(menu))
        execute("(function(){var menu=document.getElementById('__desire_hl_menu');"
                "if(menu) menu.querySelector('button:last-child').click(); return 'clicked';})()")
        time.sleep(0.6)
        remaining = execute("document.querySelectorAll('mark[data-desire-hl-id]').length")
        ok("菜单删除：DOM 清掉", str(remaining) == "0", str(remaining))
        ok("菜单删除：记录清掉", annotations() == [], str(annotations()))
        ok("摘录随删除移除",
           not any(e.get("content") == "alpha beta gamma" for e in excerpts()),
           str(excerpts())[:300])

        ambiguous = call("POST", "/annotations", {"text": "repeat me", "colorIndex": 2})
        time.sleep(0.5)
        ok("歧义 quote 存记录但不标",
           ambiguous.get("ok") is True
           and str(execute("document.querySelectorAll('mark[data-desire-hl-id]').length")) == "0",
           str(ambiguous)[:200])
        if ambiguous.get("id"):
            call("POST", "/annotations/remove", {"id": ambiguous["id"]})
            time.sleep(0.4)

        contextual = call("POST", "/annotations", {
            "text": "repeat me", "colorIndex": 0, "prefix": "repeat me"})
        time.sleep(0.6)
        parent = execute("(function(){var m=document.querySelector('mark[data-desire-hl-id]');"
                         "return m&&m.closest('p')?m.closest('p').id:'';})()")
        ok("prefix 消歧命中第二个段落",
           contextual.get("ok") is True and parent == "p3", f"{parent} / {str(contextual)[:160]}")
        if contextual.get("id"):
            call("POST", "/annotations/remove", {"id": contextual["id"]})
            time.sleep(0.4)
        ok("收尾无残留高亮",
           str(execute("document.querySelectorAll('mark[data-desire-hl-id]').length")) == "0")
    finally:
        server.shutdown()
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\n网页高亮 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
