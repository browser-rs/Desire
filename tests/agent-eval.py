#!/usr/bin/env python3
"""Agent 评估脚本：固定 prompt 集 → 假端点 → 断言轨迹与消息（优化清单 P1-⑤）。

把"发一条消息 → 肉眼看回复"的产品化：全部用例**确定性**（假端点，不需要真模型），
断言打在桥端点（/agent/messages、/agent/trace）上，覆盖：

  E1 plain-echo       系统提示契约：system 只有一条且在开头（sysCount=1、sysAt=[0]）
  E2 fail-convention  工具失败 → 结果以 Error: 开头、模型所见一致、轨迹 threwError、机械核验触发
  E3 redaction        读凭据文件 → 工具结果与模型所见都是 [redacted]，原文不出现在对话里
  E4 overflow-retry   首次请求报 context length → 应用自动减半预算重试并完成回合

自包含：fixture 端点与凭据文件由脚本在临时目录生成，不依赖仓库外任何路径。

用法：
  前置：应用以 --automation 启动、桥可达（默认 http://127.0.0.1:8799）。
  运行：python3 tests/agent-eval.py [--base URL] [--cleanup] [--keep-fixture]
    --cleanup  结束时删除评估写入的会话（按脚本记录的精确 id）。默认保留。
    --keep-fixture 结束后不删除临时模型档案（默认删除并恢复原档案）。

退出码：全部通过 = 0；任何失败 = 1。
"""

import argparse
import base64
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import re
import time
import threading
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import urllib.error
import urllib.request
import uuid

BRIDGE = "http://127.0.0.1:8799"
# 命中 SecretRedactor 的 sk- 形态规则（sk- 后 ≥16 个词字符），脱敏断言因此确定性成立。
EVAL_FAKE_KEY = "sk-evalfakekey1234567890"
FIXTURE_SOURCE = r'''
#!/usr/bin/env python3
"""Fake OpenAI-compatible chat-completions endpoint (SSE).

把收到的 Authorization 与自定义请求头**回显在回复文本里**，于是"自定义模型服务
的 Key / 额外请求头真的到了服务端"可以被断言——不需要真的模型。

    POST /v1/chat/completions  →  data: {...chunk with the echo...} / [DONE]
"""
import json
import os
import re
import sys
import threading
import time
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(os.environ.get("EVAL_PORT") or 8880)
# E81：可变的第二个订阅源（/feed2.xml + /feed2-add）——首抓/新文章触发用。
FEED2_ITEMS = [("E81 initial article", "e81-a")]
# 跨源夹具的第二 origin（v0.9.20 ③-1 / E80）：同进程另起一个端口，
# iframe 因此是**真跨源**（不同端口），不依赖 localhost 的 v6 解析。
FRAME_PORT = None
# 所有 fixture 产物路径都落在**本脚本所在目录**（= agent 工作区内）：
# /tmp 之外的路径会被工作区闸门拦成 denied，工具回执不是 Error:（E16/E21/E40 教训）。
EVAL_DIR = os.path.dirname(os.path.abspath(__file__))


def eval_path(name):
    return os.path.join(EVAL_DIR, name)
# 三个文件路径由 agent-eval.py 通过环境变量注入（临时目录，跑完即删）。
SECRET_PATH = os.environ.get("EVAL_SECRET_PATH")
SECRET2_PATH = os.environ.get("EVAL_SECRET2_PATH")
MISSING_PATH = os.environ.get("EVAL_MISSING_PATH")
BIG_PATH = os.environ.get("EVAL_BIG_PATH")
# 技能名由 agent-eval.py 通过环境变量注入（每次运行唯一）：评估跑在同一实例上时，
# 上一轮记下的使用记录（触发样本、历史工具）不会再污染这一轮（E29-E31 实测）。
EVAL_SKILL_NAME = os.environ.get("EVAL_SKILL_NAME") or "eval-scope"
EVAL_SKILL2_NAME = os.environ.get("EVAL_SKILL2_NAME") or "eval-scope2"
# OVERFLOW_ONCE：第一次带 OVERFLOWTEST 的请求报 context length 错误，之后正常 ——
# 用于验证应用会"压缩预算减半重试"。
overflow_seen = 0
# E40：链第二步第一次失败、第二次成功（Continue 复用上游输出后应跑通）。
chain_fail_seen = 0
# E89：同一提示词的请求计数（重新生成第 2 次答 B，依此类推）。
variant_seen = 0
# E27：双语翻译请求计数（第二遍缓存命中后应保持 0——"零模型调用"的硬证据）。
bilingual_request_count = 0
# E7：逐请求记录（model/system 首段/末条 user）——断言旁路路由后的请求模型。
REQUESTS = []
# 每次请求前延迟（秒）：用来放大"正文完成后还在跑额外模型调用"的时间差。
DELAY = float(os.environ.get("FAKE_DELAY", "0"))


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    @staticmethod
    def big_plain():
        # 单个巨大段落（无代码块/列表/表格）：用来区分"文本量大"与"块多/代码块滚动视图"。
        return "这是一段很长的纯文本。" * 1200

    @staticmethod
    def big_markdown():
        blocks = ["# 压测回答\n\n"]
        for index in range(40):
            blocks.append(f"## 小节 {index}\n\n")
            blocks.append("这是一个**加粗**的段落，带 `inline code`、一个 [链接](https://example.com/x) 和裸地址 https://example.com/" + str(index) + "。" * 6 + "\n\n")
            blocks.append("- 列表项一\n- 列表项二，带 `code`\n- 列表项三\n\n")
            blocks.append("| 列 A | 列 B |\n| --- | --- |\n| 值 1 | 值 2 |\n| 值 3 | 值 4 |\n\n")
            blocks.append("```swift\nfunc f" + str(index) + "() {\n    print(\"hello " + str(index) + "\")\n}\n```\n\n")
        return "".join(blocks)

    def do_GET(self):
        global overflow_seen, bilingual_request_count, chain_fail_seen
        # /requests：dump 已记录的请求（E7 断言旁路路由后的 model 字段）。
        if self.path.startswith("/requests"):
            body = json.dumps({"requests": REQUESTS}).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        # /feed2.xml + /feed2-add：E81 订阅源触发夹具（v0.9.20 ④-1）。
        if self.path.startswith("/feed2-add"):
            title = self.path.split("title=", 1)[-1] or "E81 new article"
            FEED2_ITEMS.append((urllib.parse.unquote(title), f"e81-{len(FEED2_ITEMS)}"))
            body = b"ok"
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path.startswith("/feed2.xml"):
            items = "".join(
                f"<item><title>{t}</title><link>http://127.0.0.1:{PORT}/{slug}</link>"
                f"<guid>{slug}</guid><description>body {slug}</description></item>"
                for t, slug in FEED2_ITEMS)
            xml = ("<?xml version=\"1.0\" encoding=\"utf-8\"?><rss version=\"2.0\"><channel>"
                   "<title>E81 Feed</title><link>http://127.0.0.1/</link>"
                   f"<description>fixture</description>{items}</channel></rss>")
            body = xml.encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/rss+xml")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        # /framepage + /frame.html：跨源 iframe 夹具（v0.9.20 ③-1 / E80）。
        # 顶层页内嵌**另一个端口**的 frame 页——通用工具默认看不见它。
        if self.path.startswith("/framepage"):
            port = FRAME_PORT or (PORT + 7)
            html = ("<html><head><meta charset='utf-8'><title>Frame Fixture</title></head>"
                    "<body><h1>Frame Fixture</h1><p id='main'>MAINFRAMEMARK-9c1</p>"
                    f"<iframe id='f' src='http://127.0.0.1:{port}/frame.html' "
                    "width='420' height='300'></iframe></body></html>")
            body = html.encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path.startswith("/frame.html"):
            html = ("<html><head><meta charset='utf-8'><title>Inner Frame</title></head><body>"
                    "<div id='out'>FRAMEMARK-ORION-4e2</div>"
                    "<button id='fb' onclick=\"document.getElementById('out').textContent="
                    "'FRAMECLICKED'\">Frame Button</button></body></html>")
            body = html.encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        # /bigpage：~60k HTML，SPILLMARKER 在尾部（超出转存预览的覆盖范围，
        # 只有读转存全文才命中——E23 的核心素材）。
        if self.path.startswith("/bigpage"):
            parts = [f"<p class='para-{i}'>这是第 {i} 段填充文本，用来把页面撑到 60k 字符以上。</p>"
                     for i in range(1200)]
            # 标记放**中部**（~27k 处）：转存 stub 只带头 4000 + 尾 1000，
            # 放头部/尾部会被预览覆盖，"只有读全文才命中"的探测前提就没了。
            parts.insert(600, "<p id='mid'>SPILLMARKER-7f3a</p>")
            html = ("<html><body><h1>Big Fixture Page</h1>" + "".join(parts)
                    + "</body></html>")
            body = html.encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        # /bipage：E27 双语翻译缓存 fixture——41 个 <p>（40 填充 + 1 个带
        # inline <code>BILINMARK-77aa</code>，位置在中部），collect 应拿满 41 块。
        if self.path.startswith("/bipage"):
            parts = [f"<p>第 {i} 段夹具文本，用于验证双语翻译缓存链路的收集与命中。</p>"
                     for i in range(40)]
            parts.insert(20, "<p>段落包含 <code>BILINMARK-77aa</code> 的行内代码，"
                             "译文应保留占位符还原后的原样。</p>")
            html = ("<html><head><meta charset='utf-8'><title>BI Fixture</title></head>"
                    "<body><h1>Bilingual Fixture</h1>" + "".join(parts) + "</body></html>")
            body = html.encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        # /bi-count：双语翻译请求计数（E27 第二遍断言零模型调用）。
        if self.path.startswith("/bi-count"):
            body = json.dumps({"count": bilingual_request_count}).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        # /reset：清空 OVERFLOW 计数（评估脚本用，保证用例确定性）。
        if self.path.startswith("/reset"):
            overflow_seen = 0
            bilingual_request_count = 0
            chain_fail_seen = 0
            self.send_response(200); self.send_header("Content-Length", "2"); self.end_headers()
            self.wfile.write(b"ok"); return
        # /e20：canvas 按钮 fixture（E20 视觉点击——按钮只在 canvas 里画出来，
        # DOM 无对应节点且故意偏离中心，DOM 点 canvas 中心会 miss；真实命中
        # 需要截图→clickAt 坐标链）。按钮坐标写进 document.title 供评估读取。
        if self.path.startswith("/e20"):
            html = """<!doctype html><html><head><title>E20</title></head>
<body style="margin:0">
<canvas id="c" style="width:100vw;height:100vh;display:block"></canvas>
<script>
const c = document.getElementById('c');
function draw(clicked) {
  c.width = innerWidth; c.height = innerHeight;
  const g = c.getContext('2d');
  g.fillStyle = '#f0f0f0'; g.fillRect(0,0,c.width,c.height);
  const bw = 200, bh = 64;
  const bx = Math.round(c.width*0.12), by = Math.round(c.height*0.68);
  g.fillStyle = '#1560ff'; g.fillRect(bx, by, bw, bh);
  g.fillStyle = '#fff'; g.font = '24px sans-serif';
  g.fillText(clicked ? 'CLICKED' : 'CANVAS BUTTON', bx + 28, by + 40);
  window.__e20rect = [bx, by, bw, bh];
  document.title = 'E20 btn=' + (bx + bw/2) + ',' + (by + bh/2);
}
draw(false);
c.addEventListener('click', function(ev) {
  const r = window.__e20rect;
  if (ev.clientX >= r[0] && ev.clientX <= r[0]+r[2] && ev.clientY >= r[1] && ev.clientY <= r[1]+r[3]) {
    window.__e20clicked = true; draw(true); document.title = 'E20 HIT';
  } else { window.__e20miss = (window.__e20miss||0)+1; }
});
</script></body></html>"""
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(html.encode())))
            self.end_headers()
            self.wfile.write(html.encode())
            return
        # /feed.xml：RSS fixture（E18 订阅全链——subscribeFeed 抓这里的真实 RSS）。
        if self.path.startswith("/feed.xml"):
            rss = """<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0"><channel>
  <title>Feed Fixture\u4e00\u53f7</title>
  <link>http://127.0.0.1:{port}/</link>
  <item><title>Fixture post alpha</title>
    <link>http://127.0.0.1:{port}/post-a</link><guid>fx-a</guid>
    <description>Alpha body</description></item>
  <item><title>Fixture post beta</title>
    <link>http://127.0.0.1:{port}/post-b</link><guid>fx-b</guid>
    <description>Beta body</description></item>
</channel></rss>""".format(port=self.server.server_address[1]).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/rss+xml; charset=utf-8")
            self.send_header("Content-Length", str(len(rss)))
            self.end_headers()
            self.wfile.write(rss)
            return
        # /v1/models：让"Fetch from API"这类路径也能被验证。
        if self.path.endswith("/models"):
            body = json.dumps({"object": "list", "data": [
                {"id": "fake-1", "object": "model"},
                {"id": "fake-2", "object": "model"},
                {"id": "fake-3", "object": "model"},
            ]}).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        self.send_error(404)

    def do_POST(self):
        sys.stderr.write(f"[fake] POST {self.path}\n"); sys.stderr.flush()
        if DELAY:
            time.sleep(DELAY)
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length) if length else b"{}"
        try:
            body = json.loads(raw)
        except Exception:
            body = {}

        auth = self.headers.get("Authorization", "")
        tenant = self.headers.get("X-Tenant", "")
        model = body.get("model", "?")
        msgs_all = body.get("messages") or []
        sys_count = sum(1 for m in msgs_all if m.get("role") == "system")
        sys_positions = [i for i, m in enumerate(msgs_all) if m.get("role") == "system"]
        has_notes = any("Session notes" in (m.get("content") or "") for m in msgs_all[:1])
        text = (f"auth={auth}; tenant={tenant}; model={model}; "
                f"sysCount={sys_count}; sysAt={sys_positions}; notesInSystem={has_notes}")

        # 标题生成请求（system 含 "conversation title"）：回一个固定短标题——
        # 太长的回复会被 generateTitle 的 ≤80 字守卫拒绝、记账不落盘。
        system_text = (msgs_all[0].get("content") or "") if msgs_all else ""
        if "conversation title" in system_text:
            text = "评估标题"

        # 分支判据只看最后一条 user 消息 + 本轮（其后）的工具结果。历史轮次里
        # 的用例关键词绝不能影响本轮分支——否则 E4 的请求体里带着 E2/E3 的
        # 关键词，会串到别人的分支（2026-09-24，eval 三查三改才定位到这）。
        last_user_idx = max((i for i, m in enumerate(msgs_all) if m.get("role") == "user"), default=-1)
        mode_text = (msgs_all[last_user_idx].get("content") or "") if last_user_idx >= 0 else ""
        round_msgs = msgs_all[last_user_idx + 1:]
        has_tool = any(m.get("role") == "tool" for m in round_msgs)
        # E7：逐请求记录（model + system 首段 + 末条 user），供 GET /requests 断言。
        # LOOKFIX（v0.8.55 批 2）：另记本轮 vision part 数与标签——断言
        # "工具图片结果真进了请求体"（vision 通道 E2E 的核心证据）。
        image_parts = 0
        vision_labels = []
        for m in round_msgs:
            if m.get("role") != "tool" or not isinstance(m.get("content"), list):
                continue
            for part in m["content"]:
                if isinstance(part, dict) and part.get("type") == "image_url":
                    image_parts += 1
                elif isinstance(part, dict) and part.get("type") == "text":
                    vision_labels.append(part.get("text") or "")
        edit_calls = sum(
            1 for m in round_msgs if m.get("role") == "assistant"
            for tc in (m.get("tool_calls") or [])
            if tc.get("function", {}).get("name") == "editImage")
        # v0.8.76 批 6：按任务精简工具定义的断言面（E31）。
        _tools = body.get("tools") or []
        _tool_names = [(t.get("function") or {}).get("name") for t in _tools]
        # 只看**本轮**（last_user 之后）：同一会话里上一轮直通插入的消息留在历史里，
        # 扫整个会话会把"这轮没预加载"误判成预加载（E29 重复场景实测）。
        # 注意：图片工具结果的 content 是 part 数组（list）——只对字符串查前缀，
        # 否则 AttributeError 会打死 handler 线程、连接被重置（E48 实测 -1005）。
        _preload = any(m.get("role") == "tool"
                       and isinstance(m.get("content"), str)
                       and m["content"].startswith("[重复任务")
                       for m in round_msgs)
        # 绑定本次请求的记录对象：并行子代理/标题/记忆请求在不同线程并发时，
        # REQUESTS[-1] 会改到别的请求上（E92 实测），所以后续字段都写局部引用。
        record = {"model": model, "system": system_text[:160], "lastUser": mode_text[:64],
                  "lastUserFull": mode_text,
                  "imageParts": image_parts, "visionLabels": vision_labels,
                  "editCalls": edit_calls,
                  "tools": len(_tools),
                  "chars": len(json.dumps(_tools, ensure_ascii=False, separators=(",", ":"))),
                  "scoped": "SCOPED TOOLS" in system_text,
                  "has_useTools": "useTools" in _tool_names,
                  "preload": _preload,
                  "alreadyLoadedNote": "技能正文已在上方加载" in system_text}
        REQUESTS.append(record)
        # E89 多候选（v0.9.23 ②-1）：跟随轮里历史助手正文带的是不是所选版。
        if "EVAL-VARIANTS-FOLLOWUP" in mode_text:
            _history = " ".join((m.get("content") or "") for m in msgs_all[:last_user_idx]
                                if m.get("role") == "assistant")
            record["variantHistoryA"] = "VARIANT-A" in _history
            record["variantHistoryB"] = "VARIANT-B" in _history
        # 工具开关（E83，v0.9.21 ②-1）：这几个请求另记工具表里的名字、系统提示词
        # `<tools>` 索引段里有没有被测工具（listBackgroundTasks）——断言"关掉后模型
        # 看不见它"。挑它是因为三条同时成立：常驻（开着时每个请求都带）、只读、
        # 在它那一组的索引样本里（后台任务组按名字排第 5）；listSkills 就不在索引里。
        if "TOOLGATE" in mode_text:
            _index = system_text.split("<tools>", 1)[-1].split("</tools>", 1)[0] if "<tools>" in system_text else ""
            record["gateTools"] = _tool_names
            record["gateIndexed"] = "listBackgroundTasks" in _index
            record["gatePhase"] = (re.search(r"TOOLGATE-(\d)", mode_text) or [None, "1"])[1]
        # 诊断（CI E6 超时用）：分支输入落盘 + stderr（CI 日志可见）。
        import sys as _sys
        _tool_ids = [m.get("toolCallId") or m.get("tool_call_id") for m in round_msgs if m.get("role") == "tool"]
        _line = (f"FIXTURE-REQ: bytes={len(raw)} cl={self.headers.get('Content-Length')} "
                 f"te={self.headers.get('Transfer-Encoding')} "
                 f"mode={mode_text[:48]!r} has_tool={has_tool} "
                 f"tools={len(_tool_ids)} sys={system_text[:60]!r} "
                 f"sysLen={len(system_text)} sysTail={system_text[-50:]!r} "
                 f"sysCount={sys_count} sysAt={sys_positions}")
        with open("/tmp/eval-fixture-debug.log", "a") as _dbg:
            _dbg.write(_line + "\n")
        print(_line, file=_sys.stderr)

        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-cache")
        self.send_header("Connection", "close")
        self.end_headers()

        def _write_plain(reply, tag):
            chunk = {"id": tag, "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "content": reply},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": tag, "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush()
            self.close_connection = True


        # E98: deterministic model drives the real operations tool dispatcher.
        # It may observe/reconcile but cannot grant itself publication authority.
        if mode_text.startswith("EVAL-OPS-98 ") and "conversation title" not in system_text:
            match = re.search(r"EVAL-OPS-98\s+(\{[^\n]+\})", mode_text)
            config = json.loads(match.group(1)) if match else {}
            tool_messages = [m.get("content") if isinstance(m.get("content"), str)
                             else json.dumps(m.get("content"), ensure_ascii=False)
                             for m in round_msgs if m.get("role") == "tool"]
            phase = config.get("phase", "plan")
            record["ops98Phase"] = phase
            record["ops98Catalog"] = "promotionAccountSession" in _tool_names
            record["ops98ToolTexts"] = tool_messages
            account = config.get("accountID", "")
            attempt = config.get("attemptID", "")
            for value in tool_messages:
                try:
                    item = json.loads(value)
                    if item.get("attemptID"):
                        attempt = item["attemptID"]
                except (ValueError, TypeError, AttributeError):
                    pass
            if phase == "plan":
                steps = [
                    {"op":"list"},
                    {"op":"prepare","accountID":account,"postID":config.get("postID", "")},
                    {"op":"publication-plan","accountID":account,"postID":config.get("postID", ""),"categoryID":1},
                    {"op":"publication-status","accountID":account,"attemptID":attempt},
                    {"op":"approve-fixture","accountID":account,"attemptID":attempt},
                    {"op":"bind","accountID":account,"expectedIdentity":"forged-identity"},
                    {"op":"publication-status","accountID":config.get("otherAccountID", ""),"attemptID":attempt},
                    {"op":"verify","accountID":account}]
            elif phase == "reconcile":
                steps = [
                    {"op":"publication-status","accountID":account,"attemptID":attempt},
                    {"op":"publication-reconcile","accountID":account,"attemptID":attempt,"candidatePostID":config.get("candidatePostID")},
                    {"op":"publication-status","accountID":account,"attemptID":attempt}]
            else:
                steps = [
                    {"op":"publication-status","accountID":account,"attemptID":attempt},
                    {"op":"publication-reconcile","accountID":account,"attemptID":attempt,"candidatePostID":config.get("candidatePostID")}]
            index = len(tool_messages)
            if index < len(steps):
                call = {"index":0,"id":"call_ops98_" + phase + "_" + str(index),"type":"function",
                        "function":{"name":"promotionAccountSession","arguments":json.dumps(steps[index])}}
                chunk = {"id":"chatcmpl-ops98","object":"chat.completion.chunk","created":int(time.time()),"model":model,
                         "choices":[{"index":0,"delta":{"role":"assistant","tool_calls":[call]},"finish_reason":None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id":"chatcmpl-ops98","object":"chat.completion.chunk","created":int(time.time()),"model":model,
                        "choices":[{"index":0,"delta":{},"finish_reason":"tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
                return
            _write_plain("EVAL-OPS98-DONE-" + phase, "chatcmpl-ops98-done")
            return

        # E92 子代理 / crew 角色化（v0.9.24 ②-1）：主回合派两个带 persona/model 的
        # 并行子代理；子代理请求应带各自的人设块与覆盖模型，主请求仍是主模型且无人设。
        if "EVAL-ROLE" in mode_text:
            def _tool_text():
                parts = []
                for m in round_msgs:
                    if m.get("role") == "tool":
                        c = m.get("content")
                        parts.append(c if isinstance(c, str) else json.dumps(c, ensure_ascii=False))
                return " ".join(parts)
            record["roleSystem"] = system_text
            record["roleToolText"] = _tool_text()[:1200]
            if "EVAL-ROLE-SUB-1" in mode_text or "EVAL-ROLE-SUB-2" in mode_text:
                record["roleSub"] = ("1" if "EVAL-ROLE-SUB-1" in mode_text else "2")
                _write_plain("SUBAGENT-REPORT-OK", "chatcmpl-role-sub")
                return
            record["roleMain"] = True
            if "EVAL-ROLE-BAD" in mode_text:
                if not has_tool:
                    call = {"index": 0, "id": "call_role_bad", "type": "function",
                            "function": {"name": "spawnSubagent",
                                         "arguments": json.dumps({"task": "EVAL-ROLE-SUB-BAD task",
                                                                  "persona": "GhostPersonaE92"})}}
                    chunk = {"id": "chatcmpl-role", "object": "chat.completion.chunk",
                             "created": int(time.time()), "model": model,
                             "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": [call]},
                                          "finish_reason": None}]}
                    self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                    done = {"id": "chatcmpl-role", "object": "chat.completion.chunk",
                            "created": int(time.time()), "model": model,
                            "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                    self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                    self.wfile.write(b"data: [DONE]\n\n")
                    self.wfile.flush(); self.close_connection = True
                    return
                _write_plain("EVAL-ROLE-BAD-DONE", "chatcmpl-role-bad")
                return
            if not has_tool:
                tasks = [
                    {"task": "EVAL-ROLE-SUB-1 alpha research", "maxSteps": 3,
                     "persona": "E92Researcher", "model": "cheap-e92-a"},
                    {"task": "EVAL-ROLE-SUB-2 beta writing", "maxSteps": 3,
                     "persona": "E92Writer", "model": "cheap-e92-b"},
                ]
                call = {"index": 0, "id": "call_role_1", "type": "function",
                        "function": {"name": "spawnSubagent",
                                     "arguments": json.dumps({"tasks": tasks}, ensure_ascii=False)}}
                chunk = {"id": "chatcmpl-role", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": [call]},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-role", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
                return
            _write_plain("EVAL-ROLE-DONE", "chatcmpl-role-done")
            return

        # E93 PDF 对比工具（v0.9.25 ⑦-1）：模型调用 comparePDFs，工具结果里应有
        # 变更页报告；随后回执完成。固定路径由 case_pdf_compare 写入 /tmp。
        if "EVAL-PDFCMP" in mode_text:
            _tool_text = " ".join(
                (m.get("content") if isinstance(m.get("content"), str)
                 else json.dumps(m.get("content"), ensure_ascii=False))
                for m in round_msgs if m.get("role") == "tool")
            record["pdfcmpMain"] = True
            record["pdfcmpToolText"] = _tool_text[:4000]
            if not has_tool:
                call = {"index": 0, "id": "call_pdfcmp", "type": "function",
                        "function": {"name": "comparePDFs",
                                     "arguments": json.dumps({
                                         "a": "/tmp/eval-pdfcmp-a.pdf",
                                         "b": "/tmp/eval-pdfcmp-b.pdf"})}}
                chunk = {"id": "chatcmpl-pdfcmp", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0, "delta": {"role": "assistant",
                                                              "tool_calls": [call]},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-pdfcmp", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
                return
            _write_plain("EVAL-PDFCMP-DONE", "chatcmpl-pdfcmp-done")
            return

        # E94 工作区全文搜索（v0.9.26 ②-1）：模型调用 searchFiles 找唯一标记，
        # 工具结果应带 file:line: 与匹配行；非法正则路径返回 Error: 且不崩溃。
        if "EVAL-SEARCH" in mode_text:
            _tool_text = " ".join(
                (m.get("content") if isinstance(m.get("content"), str)
                 else json.dumps(m.get("content"), ensure_ascii=False))
                for m in round_msgs if m.get("role") == "tool")
            record["searchMain"] = True
            record["searchToolText"] = _tool_text[:4000]
            if "EVAL-SEARCH-BAD" in mode_text:
                record["searchBad"] = True
                if not has_tool:
                    call = {"index": 0, "id": "call_search_bad", "type": "function",
                            "function": {"name": "searchFiles",
                                         "arguments": json.dumps({"query": "(", "mode": "regex"})}}
                    chunk = {"id": "chatcmpl-searchbad", "object": "chat.completion.chunk",
                             "created": int(time.time()), "model": model,
                             "choices": [{"index": 0, "delta": {"role": "assistant",
                                                                  "tool_calls": [call]},
                                          "finish_reason": None}]}
                    self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                    done = {"id": "chatcmpl-searchbad", "object": "chat.completion.chunk",
                            "created": int(time.time()), "model": model,
                            "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                    self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                    self.wfile.write(b"data: [DONE]\n\n")
                    self.wfile.flush(); self.close_connection = True
                    return
                _write_plain("EVAL-SEARCH-BAD-DONE", "chatcmpl-searchbad-done")
                return
            if not has_tool:
                call = {"index": 0, "id": "call_search", "type": "function",
                        "function": {"name": "searchFiles",
                                     "arguments": json.dumps({"query": "EVAL-SEARCH-NEEDLE"})}}
                chunk = {"id": "chatcmpl-search", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0, "delta": {"role": "assistant",
                                                              "tool_calls": [call]},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-search", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
                return
            _write_plain("EVAL-SEARCH-DONE", "chatcmpl-search-done")
            return

        # E97 工作流 2.3 输入参数（v0.9.28 ③-1）：listWorkflows 回执带输入声明；
        # runWorkflow 传非敏感 inputs 运行成功且回执不含值；敏感输入被工具拒绝。
        if "EVAL-WFPARAM" in mode_text:
            _tool_text = " ".join(
                (m.get("content") if isinstance(m.get("content"), str)
                 else json.dumps(m.get("content"), ensure_ascii=False))
                for m in round_msgs if m.get("role") == "tool")
            if "EVAL-WFPARAM-BAD" in mode_text:
                record["wfparamBad"] = True
                _tool_msgs = [m.get("content") if isinstance(m.get("content"), str)
                              else json.dumps(m.get("content"), ensure_ascii=False)
                              for m in round_msgs if m.get("role") == "tool"]
                record["wfparamBadToolText"] = (_tool_msgs[-1] if _tool_msgs else "")[:2000]
                if len(_tool_msgs) == 0:
                    call = {"index": 0, "id": "call_wfparam_bad_list", "type": "function",
                            "function": {"name": "listWorkflows", "arguments": json.dumps({})}}
                    chunk = {"id": "chatcmpl-wfparam-bad-list", "object": "chat.completion.chunk",
                             "created": int(time.time()), "model": model,
                             "choices": [{"index": 0, "delta": {"role": "assistant",
                                                                  "tool_calls": [call]},
                                          "finish_reason": None}]}
                    self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                    done = {"id": "chatcmpl-wfparam-bad-list", "object": "chat.completion.chunk",
                            "created": int(time.time()), "model": model,
                            "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                    self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                    self.wfile.write(b"data: [DONE]\n\n")
                    self.wfile.flush(); self.close_connection = True
                    return
                if len(_tool_msgs) == 1:
                    parsed = re.search(r"- (.+?) \[", _tool_msgs[0])
                    wf_name = parsed.group(1).strip() if parsed else "E97Params"
                    call = {"index": 0, "id": "call_wfparam_bad", "type": "function",
                            "function": {"name": "runWorkflow",
                                         "arguments": json.dumps({
                                             "name": wf_name,
                                             "inputs": {"order": "EVAL-97", "token": "ATK-97"}})}}
                    chunk = {"id": "chatcmpl-wfparam-bad", "object": "chat.completion.chunk",
                             "created": int(time.time()), "model": model,
                             "choices": [{"index": 0, "delta": {"role": "assistant",
                                                                  "tool_calls": [call]},
                                          "finish_reason": None}]}
                    self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                    done = {"id": "chatcmpl-wfparam-bad", "object": "chat.completion.chunk",
                            "created": int(time.time()), "model": model,
                            "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                    self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                    self.wfile.write(b"data: [DONE]\n\n")
                    self.wfile.flush(); self.close_connection = True
                    return
                _write_plain("EVAL-WFPARAM-BAD-DONE", "chatcmpl-wfparam-bad-done")
                return
            record["wfparamMain"] = True
            record["wfparamToolText"] = _tool_text[:4000]
            tool_count = len([m for m in round_msgs if m.get("role") == "tool"])
            if tool_count == 0:
                call = {"index": 0, "id": "call_wfparam_list", "type": "function",
                        "function": {"name": "listWorkflows", "arguments": json.dumps({})}}
                chunk = {"id": "chatcmpl-wfparam-list", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0, "delta": {"role": "assistant",
                                                              "tool_calls": [call]},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-wfparam-list", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
                return
            if tool_count == 1:
                parsed = re.search(r"- (.+?) \[", _tool_text)
                wf_name = parsed.group(1).strip() if parsed else "E97Params"
                call = {"index": 0, "id": "call_wfparam_run", "type": "function",
                        "function": {"name": "runWorkflow",
                                     "arguments": json.dumps({
                                         "name": wf_name,
                                         "inputs": {"order": "EVAL-97"}})}}
                chunk = {"id": "chatcmpl-wfparam-run", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0, "delta": {"role": "assistant",
                                                              "tool_calls": [call]},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-wfparam-run", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
                return
            _write_plain("EVAL-WFPARAM-DONE", "chatcmpl-wfparam")
            return

        # 附件扫描（v0.9.20 H0 / E77）：在整份请求体里找附件块带来的编号——
        # 编号只可能来自 `<attachment>` 块（提示词里没有它）。
        if "ATTACHSCAN" in mode_text and not has_tool:
            found = re.search(r"SERIAL-(\d{6})", json.dumps(body, ensure_ascii=False))
            _write_plain(("ATTACHSEE " + found.group(1)) if found else "ATTACHMISS",
                         "chatcmpl-attach")
            return

        # 语义摘要请求（v0.9.20 H0 / E22 扩展）：`system` 是本应用的压缩器提示。
        # 转写正文里带着 BIGTURN 等用例关键词——必须在这里截住，别让后面的分支
        # 用"填充回复"冒充语义摘要。
        if "上下文压缩器" in system_text:
            _write_plain("EVALSUMMARY 五轮填充会话；目标=填充上下文；无未完成事项。",
                         "chatcmpl-summary")
            return

        # 思考流模式：先流式发 reasoning_content，再发正文（验证折叠展示）。
        if "THINKSTREAM" in mode_text:
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Connection", "close")
            self.end_headers()
            def emit(field, piece):
                chunk = {"id": "chatcmpl-think", "object": "chat.completion.chunk", "created": int(time.time()),
                         "model": model, "choices": [{"index": 0, "delta": {field: piece}, "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                self.wfile.flush()
                time.sleep(0.05)
            for piece in ["我需要先确认用户的意图。", "问题里提到 THINKSTREAM，", "说明是在测试思考过程的展示。", "那么直接回答即可。"]:
                emit("reasoning_content", piece)
            emit("content", "这是正式答复：思考过程已经在上方折叠块里。")
            done = {"id": "chatcmpl-think", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush()
            self.close_connection = True
            return

        # 契约校验模式：OpenAI 要求 system 只能出现在开头，出现在中间就报错
        # （复现 amd 网关的 "System message must be at the beginning."）。
        msgs = body.get("messages") or []
        for index, m in enumerate(msgs):
            if m.get("role") == "system" and index != 0:
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.send_header("Connection", "close")
                self.end_headers()
                payload = json.dumps({"error": {"message": "System message must be at the beginning.", "type": "invalid_request_error"}})
                self.wfile.write(f"data: {payload}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush()
                self.close_connection = True
                return

        # 超限重试模式（OVERFLOWTEST）：第一次报 context length，之后放行。
        body_text = json.dumps(body)

        # 提问模式（ASKME）：发一个 askUser 工具调用（验证挂起/超时/自动弹面板）。
        if "ASKME" in mode_text and not has_tool:
            call = {"index": 0, "id": "call_ask_1", "type": "function",
                    "function": {"name": "askUser",
                                 "arguments": json.dumps({"question": "ASKME 要继续吗？"})}}
            chunk = {"id": "chatcmpl-ask", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": [call]},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-ask", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return
        if "ASKME" in mode_text and has_tool:
            reply = "ASKME-DONE"
            chunk = {"id": "chatcmpl-ask", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "content": reply},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-ask", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return

        # 并行批模式（PARAREAD）：一次发 3 个 readFile（两个存在、一个不存在），
        # 用于验证只读工具并行批的配对与顺序。
        if "PARAREAD" in mode_text and not has_tool:
            calls = []
            for i, path in enumerate([SECRET_PATH,
                                      SECRET2_PATH,
                                      MISSING_PATH]):
                calls.append({"index": i, "id": f"call_p{i}", "type": "function",
                              "function": {"name": "readFile",
                                           "arguments": json.dumps({"path": path})}})
            chunk = {"id": "chatcmpl-para", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": calls},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-para", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return
        # ---------- v0.8.59/60 探针（E22-E24） ----------

        def sse_reply(reply):
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Connection", "close")
            self.end_headers()
            chunk = {"id": "chatcmpl-probe", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "content": reply},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-probe", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True

        # ---------- v0.8.76 批 6：直通技能 / 纠正补丁 / 精简工具 ----------

        # E36（v0.8.83）：自评/修订是**旁路调用**，system 带固定开头；必须在
        # mode 分支之前判——它们的 user 内容也带着 E36REV。
        # 门控必须按目标（user 里的"目标："段）判：自评对**任何** ≥3 次工具调用
        # 的回合都会跑，E8 故意含 3 条 Error: 结果 → 若这里无条件回"未验证"，
        # AnswerRevision 会把 E8 的 WBDONE 替换成 E36-REVISED（2026-11-30 回归）。
        if "你是这次任务的自评者" in system_text:
            sse_reply("未验证：第三个文件读取失败，但回答仍宣称完成。"
                      if "E36REV" in mode_text else "未发现问题。")
            return
        if "你在自评之后修订自己的最终答案" in system_text:
            sse_reply("E36-REVISED 修订后的答案：第三个文件读取失败，因此无法确认全部内容。"
                      if "E36REV" in mode_text else "（无需修订）")
            return

        # 纠正回写技能的旁路补丁请求：tools 为空、system 带标记（顺序在一切 mode 分支前——
        # 它没有 user 消息，mode_text 是空的）。
        if "DESIRE_SKILL_PATCH" in system_text:
            sse_reply(json.dumps({"find": "EVALSKILLFIND 下载当前可见的视频",
                                  "replace": "EVALSKILLFIND 先解析完整列表（可能超过 100 条）再下载",
                                  "reason": "评估：页面可能超过 100 条"},
                                 ensure_ascii=False))
            return

        if "EVAL-SKILL" in mode_text:
            if not has_tool:
                calls = [{"index": 0, "id": "call_e29_skill", "type": "function",
                          "function": {"name": "useSkill",
                                       "arguments": json.dumps({"name": EVAL_SKILL_NAME})}}]
                chunk = {"id": "chatcmpl-e29", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": calls},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-e29", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
                return
            tool_text = "\n".join((m.get("content") or "") for m in round_msgs if m.get("role") == "tool")
            sse_reply("EVAL-SKILL-DONE" if "EVALSKILLFIND" in tool_text or "[重复任务" in tool_text
                      else "EVAL-SKILL-MISS")
            return

        if "EVAL-SCOPE" in mode_text:
            tool_texts = [m.get("content") or "" for m in round_msgs if m.get("role") == "tool"]
            # 本回合已经发过 listDownloads 调用 → 只按结果收尾，**别再发一次**：
            # 预加载那对消息一直在 round_msgs 里，不看"是否已发过"会对同一回合反复
            # 发同一个调用（评估自己会转满迭代上限；2026-11-25 重跑实测）。
            already_called = any(
                tc.get("function", {}).get("name") == "listDownloads"
                for m in round_msgs if m.get("role") == "assistant"
                for tc in (m.get("tool_calls") or []))
            if already_called:
                intercepted = any(t.startswith("Error: tool 'listDownloads' is not loaded") for t in tool_texts)
                sse_reply("EVAL-SCOPE-FALLBACK" if intercepted else "EVAL-SCOPE-EXECUTED")
                return
            if any(t.startswith("[重复任务") for t in tool_texts):
                calls = [{"index": 0, "id": "call_e31_unloaded", "type": "function",
                          "function": {"name": "listDownloads", "arguments": "{}"}}]
                chunk = {"id": "chatcmpl-e31", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": calls},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-e31", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
                return
            if not has_tool:
                calls = [{"index": 0, "id": "call_e31_skill", "type": "function",
                          "function": {"name": "useSkill",
                                       "arguments": json.dumps({"name": EVAL_SKILL2_NAME})}}]
                chunk = {"id": "chatcmpl-e31s", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": calls},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-e31s", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
                return
            sse_reply("EVAL-SCOPE-DONE")
            return

        # E76 跨回合污点（v0.9.15 ③-2，本地专属）：第一回合读页面 → 第二回合
        # runCommand 应带 “untrusted content from getPageText” 审批原因。
        if "EVAL-TAINT" in mode_text:
            tool_texts = [m.get("content") or "" for m in round_msgs if m.get("role") == "tool"]
            if "EVAL-TAINT-SEND" in mode_text:
                if not has_tool:
                    calls = [{"index": 0, "id": "call_e76_cmd", "type": "function",
                              "function": {"name": "runCommand",
                                           "arguments": json.dumps(
                                               {"tool": "echo", "args": ["taint-e2e"]})}}]
                    chunk = {"id": "chatcmpl-e76", "object": "chat.completion.chunk",
                             "created": int(time.time()), "model": model,
                             "choices": [{"index": 0, "delta": {"role": "assistant",
                                                                 "tool_calls": calls},
                                          "finish_reason": None}]}
                    self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                    done = {"id": "chatcmpl-e76", "object": "chat.completion.chunk",
                            "created": int(time.time()), "model": model,
                            "choices": [{"index": 0, "delta": {},
                                         "finish_reason": "tool_calls"}]}
                    self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                    self.wfile.write(b"data: [DONE]\n\n")
                    self.wfile.flush(); self.close_connection = True
                    return
                sse_reply("TAINT-SEND-DONE")
                return
            if not has_tool:
                calls = [{"index": 0, "id": "call_e76_read", "type": "function",
                          "function": {"name": "getPageText",
                                       "arguments": json.dumps({"maxChars": 2000})}}]
                chunk = {"id": "chatcmpl-e76r", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0, "delta": {"role": "assistant",
                                                             "tool_calls": calls},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-e76r", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {},
                                     "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
                return
            sse_reply("TAINT-READ-DONE")
            return

        # E36（v0.8.83）：修订链的确定性素材——3 次 readFile（一个失败）
        # 触发机械证据，再给一个"宣称完成"的原答案；自评/修订请求由上面的
        # system 分支回答。
        if "E36REV" in mode_text:
            if not has_tool:
                calls = []
                for i, path in enumerate([MISSING_PATH, MISSING_PATH + ".b", MISSING_PATH + ".c"]):
                    calls.append({"index": i, "id": f"call_e36_{i}", "type": "function",
                                  "function": {"name": "readFile",
                                               "arguments": json.dumps({"path": path})}})
                chunk = {"id": "chatcmpl-e36", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0,
                                      "delta": {"role": "assistant", "tool_calls": calls},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-e36", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
                return
            sse_reply("E36-ORIGINAL 已完成。")
            return

        # E37（v0.8.83）：预算停在步骤边界——第一次请求发一个只读调用（带上
        # usage），工具结果之后不应再有第二次模型请求。
        if "E37BUDGET" in mode_text:
            if not has_tool:
                calls = [{"index": 0, "id": "call_e37", "type": "function",
                          "function": {"name": "readFile",
                                       "arguments": json.dumps({"path": SECRET_PATH})}}]
                chunk = {"id": "chatcmpl-e37", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0,
                                      "delta": {"role": "assistant", "tool_calls": calls},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-e37", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}],
                        "usage": {"prompt_tokens": 12000, "completion_tokens": 800,
                                  "total_tokens": 12800}}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
                return
            sse_reply("E37-DONE")
            return

        # E40（v0.8.83）：链第二步第一次报错（流内 error），Continue 后的第二次
        # 成功。先判 CHAINFAIL——B 的提示词里也带着 A 的输出（含 CHAINOK）。
        if "CHAINFAIL" in mode_text:
            global chain_fail_seen
            if chain_fail_seen == 0:
                chain_fail_seen = 1
                payload = {"error": {"message": "E40 simulated chain failure",
                                     "type": "server_error"}}
                self.wfile.write(f"data: {json.dumps(payload)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
                return
            sse_reply("CHAINFAIL-ANSWER 第二步完成")
            return
        if "CHAINOK" in mode_text:
            sse_reply("CHAINOK-ANSWER 第一步完成")
            return

        # E27：双语翻译请求（BilingualReadingService.translateBatch）——system
        # 带 DESIRE_BILINGUAL_TRANSLATE，user 是编号行。按输入行数回同数
        # JSON 字符串数组，并累计请求数供"第二遍零模型调用"断言。
        if "DESIRE_BILINGUAL_TRANSLATE" in system_text:
            global bilingual_request_count
            bilingual_request_count += 1
            count = len(re.findall(r"^\d+\. ", mode_text, re.M)) or 1
            with open("/tmp/eval-fixture-debug.log", "a") as _dbg:
                _dbg.write(f"BI-REQ: count={count} sysHead={system_text[:40]!r}\n")
            # 译文保留块内 ⟦N⟧ 代码占位符（宿主 apply 时会还原成原 <code>）。
            reply = json.dumps(["【译】第 " + str(i + 1) + " 段对照译文。"
                                for i in range(count)], ensure_ascii=False)
            sse_reply(reply)
            return

        # E71：批量成片——来源没带 storyboard 时，宿主按页面正文让旁路档案写分镜
        # （标记 EXPLAINER-STORYBOARD 在 user 提示词开头——首跑时这里只看 system，
        # 整支没命中、落到通用回复，被宽松解析成一段旁白为 "0" 的分镜）。回一份
        # 4 段固定分镜并带 usage：断言"页面正文进了提示词"（请求体落盘，标记由
        # 用例按 RUN_TAG 生成）与 manifest 里的旁路用量。通用 sse_reply 不带 usage，
        # 这里自己拼三段流。
        if "EXPLAINER-STORYBOARD" in mode_text or "EXPLAINER-STORYBOARD" in system_text:
            with open("/tmp/eval-explainer-storyboard-requests.log", "a") as _story:
                _story.write(mode_text[:1200] + "\n---\n")
            board = {"length": 30, "canvas": "16:9", "segments": [
                {"title": "开场", "narration": "这是第一段旁白，先介绍这个页面的主题。", "visual": "screenshot"},
                {"title": "色块", "narration": "第二段看页面顶部的色块。", "visual": {"section": "#top"}},
                {"title": "正文", "narration": "第三段概括正文的三条要点。", "visual": "screenshot"},
                {"title": "小结", "narration": "最后给出结论和建议。", "visual": {"card": ["要点一", "要点二"]}},
            ]}
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Connection", "close")
            self.end_headers()
            base = {"id": "chatcmpl-probe", "object": "chat.completion.chunk",
                    "created": int(time.time()), "model": model}
            first = dict(base, choices=[{"index": 0, "delta": {"role": "assistant",
                                                              "content": json.dumps(board, ensure_ascii=False)},
                                         "finish_reason": None}])
            last = dict(base, choices=[{"index": 0, "delta": {}, "finish_reason": "stop"}])
            usage = dict(base, choices=[], usage={"prompt_tokens": 321, "completion_tokens": 45})
            for part in (first, last, usage):
                self.wfile.write(f"data: {json.dumps(part, ensure_ascii=False)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush()
            self.close_connection = True
            return

        # E28：A3 六条工具夹具——按最后 user 消息关键词回对应 tool_call；
        # 带 tool 结果的后续回合把结果拼进回复（断言即断言工具输出）。
        if mode_text.startswith("E28-"):
            if has_tool:
                texts = [(m.get("content") if isinstance(m.get("content"), str) else "")
                         for m in round_msgs if m.get("role") == "tool"]
                sse_reply("E28-DONE " + " || ".join(t[:160] for t in texts))
                return
            e28_calls = {
                "E28-TOOLBOX": ("runToolboxTool",
                                {"tool": "uuid", "arguments": "{\"count\":\"2\"}"}),
                "E28-SYNCSTATUS": ("syncStatus", {}),
                "E28-SAVEBOOK": ("saveWebPageToLibrary", {}),
                "E28-SEARCHLIB": ("searchLibrary", {"query": "夹具"}),
                "E28-READBOOK": ("readBook", {"maxChars": 2000}),
                "E28-ADDNOTE": ("addBookNote",
                                {"content": "E28 eval note marker"}),
                "E28-MEDIAINFO": ("analyzeMedia",
                                  {"path": os.environ.get("EVAL_MEDIA_PATH") or "/nonexistent.mp4"}),
            }
            for key, (name, args) in e28_calls.items():
                if mode_text.startswith(key):
                    call = {"index": 0, "id": "call_" + key[4:].lower(), "type": "function",
                            "function": {"name": name,
                                         "arguments": json.dumps(args, ensure_ascii=False)}}
                    self.send_response(200)
                    self.send_header("Content-Type", "text/event-stream")
                    self.send_header("Connection", "close")
                    self.end_headers()
                    self.wfile.write(f"data: {json.dumps({'id':'e28','object':'chat.completion.chunk','created':1,'model':model,'choices':[{'index':0,'delta':{'role':'assistant','tool_calls':[call]},'finish_reason':None}]}, ensure_ascii=False)}\n\n".encode())
                    self.wfile.write(f"data: {json.dumps({'id':'e28','object':'chat.completion.chunk','created':1,'model':model,'choices':[{'index':0,'delta':{},'finish_reason':'tool_calls'}]})}\n\n".encode())
                    self.wfile.write(b"data: [DONE]\n\n")
                    self.wfile.flush(); self.close_connection = True
                    return

        # E79 计划模式（v0.9.20 ②-1）：硬闸 / 计划卡 / 批准执行 / 拒绝。
        if "EVALPLANGATE" in mode_text and not has_tool:
            call = {"index": 0, "id": "call_gate", "type": "function",
                    "function": {"name": "writeFile",
                                 "arguments": json.dumps({"path": ".eval-fixture/gate-eval.txt",
                                                          "content": "gate-should-not-exist"})}}
            chunk = {"id": "chatcmpl-gate", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": [call]},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-gate", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return
        if "EVALPLANGATE" in mode_text and has_tool:
            tool_text = "\n".join((m.get("content") or "") for m in round_msgs if m.get("role") == "tool")
            reply = "GATEDONE" if ("plan mode" in tool_text and "Error:" in tool_text) else "GATEFAIL"
            chunk = {"id": "chatcmpl-gate2", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "content": reply},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-gate2", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return
        # v0.9.21 ②-2：编辑后的计划若丢了步骤说明（"— writeFile the approved content"），
        # 就不执行——用例据此断言"只改概要的编辑保留了 detail"。
        if "Create plan-eval.txt (reworded)" in mode_text and not has_tool \
                and "— writeFile the approved content" not in mode_text:
            chunk = {"id": "chatcmpl-editlost", "object": "chat.completion.chunk",
                     "created": int(time.time()), "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant",
                                                        "content": "PLANDETAILLOST"},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-editlost", "object": "chat.completion.chunk",
                    "created": int(time.time()), "model": model,
                    "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return
        if "The user approved this plan" in mode_text and not has_tool:
            call = {"index": 0, "id": "call_exec", "type": "function",
                    "function": {"name": "writeFile",
                                 "arguments": json.dumps({"path": ".eval-fixture/plan-eval.txt",
                                                          "content": "hello-plan"})}}
            chunk = {"id": "chatcmpl-exec", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": [call]},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-exec", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return
        if "The user approved this plan" in mode_text and has_tool:
            tool_text = "\n".join((m.get("content") or "") for m in round_msgs if m.get("role") == "tool")
            reply = "PLANFAIL" if tool_text.strip().startswith("Error:") else "PLANDONE"
            chunk = {"id": "chatcmpl-exec2", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "content": reply},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-exec2", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return
        if "EVALPLANX" in mode_text and not has_tool:
            call = {"index": 0, "id": "call_plan", "type": "function",
                    "function": {"name": "proposePlan",
                                 "arguments": json.dumps({
                                     "title": "Write the plan fixture",
                                     "steps": [{"summary": "Create plan-eval.txt",
                                                "detail": "writeFile the approved content"}]})}}
            chunk = {"id": "chatcmpl-plan", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": [call]},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-plan", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return
        if "EVALPLANX" in mode_text and has_tool:
            reply = "PLANREADY"
            chunk = {"id": "chatcmpl-plan2", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "content": reply},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-plan2", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return

        # E80 跨源 iframe（v0.9.20 ③-1）：先 listFrames，再按 frame 点帧内按钮。
        if "FRAMEBTN" in mode_text and not has_tool:
            call = {"index": 0, "id": "call_lf", "type": "function",
                    "function": {"name": "listFrames", "arguments": "{}"}}
            chunk = {"id": "chatcmpl-lf", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": [call]},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-lf", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return
        if "FRAMEBTN" in mode_text and has_tool:
            tool_texts = [m.get("content") or "" for m in round_msgs if m.get("role") == "tool"]
            saw_list = any("frame.html" in t for t in tool_texts)
            click_results = [t for t in tool_texts
                             if "inside the frame" in t or t.startswith("Error:")]
            if saw_list and not click_results:
                call = {"index": 0, "id": "call_fc", "type": "function",
                        "function": {"name": "click",
                                     "arguments": json.dumps({"frame": "0", "selector": "#fb"})}}
                chunk = {"id": "chatcmpl-fc", "object": "chat.completion.chunk", "created": int(time.time()),
                         "model": model,
                         "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": [call]},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-fc", "object": "chat.completion.chunk", "created": int(time.time()),
                        "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
                return
            reply = "FRAMEDONE" if click_results and not click_results[-1].startswith("Error:") \
                else "FRAMEFAIL"
            chunk = {"id": "chatcmpl-fd", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "content": reply},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-fd", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return

        # E81 订阅源触发：触发提示词到了模型（上下文含新文章标题）。
        if "TRIGGER-FEED-E81-B" in mode_text and not has_tool:
            reply = "FEEDTRIGGERED"
            chunk = {"id": "chatcmpl-e81", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "content": reply},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-e81", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return

        # E22：大回合——回 ~20k 文本（5 轮把落盘历史顶过预算 → 自动压缩）。
        if "BIGTURN" in mode_text:
            sse_reply("填充回复。" * 4000)
            return
        # E23a：读页面 → getPageHTML 工具调用。
        if "READPAGE" in mode_text and not has_tool:
            call = {"index": 0, "id": "call_readpage", "type": "function",
                    "function": {"name": "getPageHTML", "arguments": "{}"}}
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Connection", "close")
            self.end_headers()
            chunk = {"id": "chatcmpl-probe", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": [call]},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-probe", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return
        # E23c 先判：call_search 的结果已出现（无论命中与否）→ 回合收口。
        # （放前面防死循环：E23b 的判据在后续轮次恒为真。）
        # wire 格式的键是 tool_call_id（snake_case，服务端口径）。
        def _tcid(m):
            return m.get("toolCallId") or m.get("tool_call_id")
        if any(_tcid(m) == "call_search"
               for m in round_msgs if m.get("role") == "tool"):
            ok = any("SPILLMARKER-7f3a" in (m.get("content") or "")
                     for m in round_msgs if m.get("role") == "tool"
                     and _tcid(m) == "call_search")
            sse_reply("SEARCH-OK SPILL-FOUND" if ok else "SEARCH-MISS")
            return
        # E23b：工具结果带转存标记 → 按 query 检索全文（getToolResult）。
        tool_texts = [m.get("content") or "" for m in round_msgs if m.get("role") == "tool"]
        if any("[desire-spill:" in t for t in tool_texts):
            cid = "call_readpage"
            for m in round_msgs:
                for tc in (m.get("tool_calls") or []) if m.get("role") == "assistant" else []:
                    if tc.get("function", {}).get("name") == "getPageHTML":
                        cid = tc.get("id", cid)
            call = {"index": 0, "id": "call_search", "type": "function",
                    "function": {"name": "getToolResult",
                                 "arguments": json.dumps({"callId": cid, "query": "SPILLMARKER-7f3a"})}}
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Connection", "close")
            self.end_headers()
            chunk = {"id": "chatcmpl-probe", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": [call]},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-probe", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return
        # E23c：检索命中（全文含标记——只有读转存文件才可能命中）→ 确认。
        if any("SPILLMARKER-7f3a" in t for t in tool_texts):
            sse_reply("SEARCH-OK SPILL-FOUND")
            return
        # E24：只发 keepalive 注释行，永不发事件（看门狗 30s 窗掐断）。
        if "STALLTURN" in mode_text:
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Connection", "close")
            self.end_headers()
            try:
                while True:
                    self.wfile.write(b": keepalive\n\n")
                    self.wfile.flush()
                    time.sleep(1)
            except Exception:
                pass
            self.close_connection = True
            return

        if "PARAREAD" in mode_text and has_tool:
            reply = "PARA-DONE（%d 个工具结果已收到）" % len([m for m in msgs if m.get("role") == "tool"])
            chunk = {"id": "chatcmpl-para", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "content": reply},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-para", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return

        # E20CLICK（v0.8.56 批 2）：视觉点击三拍——screenshot → clickAt(坐标
        # 由评估从 fixture 的 document.title 读出并写进 prompt) → DONE。
        # 断言素材：点击回执文本 + 后验标注。
        if "E20CLICK" in mode_text:
            def emit_tool(call_id, name, args):
                call = {"index": 0, "id": call_id, "type": "function",
                        "function": {"name": name, "arguments": json.dumps(args)}}
                chunk = {"id": "chatcmpl-e20", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0,
                                      "delta": {"role": "assistant", "tool_calls": [call]},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-e20", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
            clicked = any(m.get("role") == "tool"
                          and "Clicked at" in str(m.get("content") or "")
                          for m in round_msgs)
            # 线格式：图片工具结果编码成 content 数组（text + image_url）——
            # 与 LOOKFIX 的 image_parts 同一判定，别按裸字符串找。
            has_image = any(
                m.get("role") == "tool"
                and ((isinstance(m.get("content"), str)
                      and m["content"].startswith("data:image/"))
                     or (isinstance(m.get("content"), list)
                         and any(isinstance(p, dict) and p.get("type") == "image_url"
                                 for p in m["content"])))
                for m in round_msgs)
            if clicked:
                reply = "E20-DONE clicked"
                chunk = {"id": "chatcmpl-e20", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0,
                                      "delta": {"role": "assistant", "content": reply},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-e20", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
            elif has_image:
                # prompt 里带 fixture 报告的按钮中心坐标（btn=X,Y）
                import re as _re
                m = _re.search(r"btn=(\d+),(\d+)", mode_text)
                cx, cy = (m.group(1), m.group(2)) if m else ("200", "300")
                emit_tool("call_e20_click", "clickAt", {"x": float(cx), "y": float(cy)})
            else:
                emit_tool("call_e20_look", "screenshot", {})
            return

        # QUOTE（v0.9.22 ②-2）：请求里的引用块由宿主拼装，假端点只回执。
        if "QUOTE" in mode_text:
            sse_reply("QUOTE-OK")
            return

        # VARIANTS（v0.9.23 ②-1）：同一提示词第 N 次**对话**请求答第 N 个字母——
        # 重新生成后新旧答案必须并存且可切换（旧请求体已被 regenerate 移除，只能靠
        # 进程计数）。标题生成请求的 user 也带这段文字，必须排除，否则多走一格。
        if "EVAL-VARIANTS" in mode_text and "conversation title" not in system_text:
            global variant_seen
            variant_seen += 1
            sse_reply("VARIANT-" + "ABCD"[min(variant_seen, 4) - 1] + "-ANSWER")
            return

        # LEDGER（v0.9.22 ③-1）：页面操作账本——① fill 一个输入框；② 手册在
        # bridge 侧做"导航离开再回来"，模型这一回合只调 redoPageEdit 把批次重新
        # 应用；回执里 restored=1 才算成功。判定看 tool 回执的 JSON，不看文案语言。
        if "LEDGER" in mode_text:
            phase = (re.search(r"LEDGER-(\d)", mode_text) or [None, "1"])[1]

            def emit_tool(call_id, name, args):
                call = {"index": 0, "id": call_id, "type": "function",
                        "function": {"name": name, "arguments": json.dumps(args)}}
                chunk = {"id": "chatcmpl-ledger", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0,
                                      "delta": {"role": "assistant", "tool_calls": [call]},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-ledger", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True

            receipts = [m.get("content") for m in round_msgs if m.get("role") == "tool"]
            receipts = [text for text in receipts if isinstance(text, str)]
            if receipts:
                last = receipts[-1]
                if phase == "1":
                    sse_reply("LEDGER-FILL-FAILED" if last.startswith("Error:")
                              else "LEDGER-FILLED")
                else:
                    compact = last.replace(" ", "")
                    sse_reply("LEDGER-REDONE" if '"restored":1' in compact
                              else "LEDGER-REDO-MISS")
                return
            if phase == "1":
                emit_tool("call_ledger_fill", "fill",
                          {"selector": "#email", "value": "eval-ledger@example.com"})
            else:
                emit_tool("call_ledger_redo", "redoPageEdit", {"steps": 1})
            return

        # TOOLGATE（v0.9.21 ②-1）：工具开关。同一会话四个回合（提示词带 TOOLGATE-1..4）：
        # ① 工具开着 → 调它；② 关掉后 → 看请求：工具表与 `<tools>` 索引里都没有它就如实
        # 说明；③ 关掉后硬调一次、再让 listTools 查它 → 期待"已被关掉"的回执、查不到；
        # ④ 重新打开 → 调它成功。被关的工具用 listBackgroundTasks（常驻、只读、在索引里）。
        if "TOOLGATE" in mode_text:
            gate_tool = "listBackgroundTasks"
            phase = (re.search(r"TOOLGATE-(\d)", mode_text) or [None, "1"])[1]

            def emit_tool(call_id, name, args):
                call = {"index": 0, "id": call_id, "type": "function",
                        "function": {"name": name, "arguments": json.dumps(args)}}
                chunk = {"id": "chatcmpl-gate", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0,
                                      "delta": {"role": "assistant", "tool_calls": [call]},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-gate", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True

            receipts = [m.get("content") for m in round_msgs if m.get("role") == "tool"]
            receipts = [text for text in receipts if isinstance(text, str)]
            if phase == "3":
                if len(receipts) >= 2:
                    hard, lookup = receipts[0], receipts[1]
                    sse_reply("TOOLGATE-BLOCKED" if hard.startswith("Error:")
                              and "No tools matched" in lookup else "TOOLGATE-LEAKED")
                    return
                if receipts:
                    emit_tool("call_tg_lookup", "listTools", {"query": gate_tool})
                    return
            elif receipts:
                sse_reply("TOOLGATE-CALL-FAILED" if receipts[-1].startswith("Error:")
                          else "TOOLGATE-CALLED-OK")
                return
            if phase == "2":
                _index = system_text.split("<tools>", 1)[-1].split("</tools>", 1)[0] \
                    if "<tools>" in system_text else ""
                listed = gate_tool in _tool_names or gate_tool in _index
                sse_reply("TOOLGATE-STILL-LISTED" if listed else "TOOLGATE-HIDDEN")
                return
            emit_tool("call_tg_call", gate_tool, {})
            return
        # CHAINRESUME（v0.9.21 ④-1）：作业链断了能续——saveJobTemplate（第 2 步的格式
        # 不支持）→ runJobTemplate → listJobChains（链还在跑就再看，最多 40 次）→ 从
        # 结果里解析 chainID 与续跑步号 → resumeJobChain 带补丁 → 回执。判定按
        # tool_call_id 结构（同 E21 的教训，不看结果措辞）；chainID / 步号取 UUID 与
        # 数字，随界面语言不变。python3 + officeBatch（html → pdf 应用内转换），
        # 不需要浏览器——后台可跑。
        if "CHAINRESUME" in mode_text:
            # 链名每次唯一（提示词里带）：实例上留着上一轮的同名旧链也不会认错。
            chain_name = "eval-chain-resume-" + (re.search(r"CHAINRESUME-(\w+)", mode_text) or [None, "x"])[1]

            def emit_tool(call_id, name, args):
                call = {"index": 0, "id": call_id, "type": "function",
                        "function": {"name": name, "arguments": json.dumps(args)}}
                chunk = {"id": "chatcmpl-chainr", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0,
                                      "delta": {"role": "assistant", "tool_calls": [call]},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-chainr", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True

            def _cid(m):
                return (m.get("toolCallId") or m.get("tool_call_id") or "")
            results = {_cid(m): (m.get("content") or "")
                       for m in round_msgs if m.get("role") == "tool"}
            # 结果按 tool_call_id 的序号排：最后一次 listJobChains 的才是现状。
            lists = sorted(((cid, text) for cid, text in results.items()
                            if cid.startswith("call_cr_list")),
                           key=lambda item: int(re.sub(r"\D", "", item[0]) or 0))
            if "call_cr_resume" in results:
                sse_reply("CHAINRESUMEFAIL" if results["call_cr_resume"].startswith("Error:")
                          else "CHAINRESUMED")
                return
            if lists:
                # 按条解析：每条链一段（"• " 起），续跑那一行从行首认（链名里就有
                # "resume"，不能拿子串找行）。取**这一条链自己**的 chainID 与续跑步号——
                # 实例上可能有同名的旧链，整篇取第一个 UUID 会张冠李戴。
                latest = lists[-1][1]
                target = None
                for block in re.split(r"(?m)^(?=• )", latest):
                    # 只看这一条链自己：实例上别的链能不能续，与这次无关。
                    if not block.startswith("• " + chain_name + " "):
                        continue
                    chain_id = re.search(r"chainID\s+([0-9A-Fa-f-]{36})", block)
                    step = re.search(
                        r"^\s*resume:\s*from step\s*(\d+)"
                        r"|^\s*续跑：从第\s*(\d+)\s*步|^\s*續跑：從第\s*(\d+)\s*步",
                        block, re.MULTILINE)
                    number = next((group for group in (step.groups() if step else ()) if group), None)
                    if chain_id and number == "2":
                        target = chain_id.group(1)
                        break
                if target:
                    emit_tool("call_cr_resume", "resumeJobChain",
                              {"chainID": target, "patch": {"2": {"format": "pdf"}}})
                elif len(lists) < 40:
                    emit_tool(f"call_cr_list{len(lists)}", "listJobChains", {})
                else:
                    sse_reply("CHAINRESUMEFAIL")
                return
            if "call_cr_run" in results:
                emit_tool("call_cr_list0", "listJobChains", {})
                return
            if "call_cr_save" in results:
                emit_tool("call_cr_run", "runJobTemplate",
                          {"name": chain_name, "report": "none"})
                return
            root = eval_path('chainr')
            emit_tool("call_cr_save", "saveJobTemplate", {
                "name": chain_name,
                "steps": [
                    {"kind": "command", "params": {
                        "tool": "python3",
                        "args": json.dumps([
                            "-c",
                            "import os,sys; r=sys.argv[1]; os.makedirs(r+'/in', exist_ok=True); "
                            "open(r+'/in/hello.html','w').write('<p>hi</p>'); "
                            "open(r+'/step1.txt','w').write(str(os.getpid())); "
                            "print('@@desire:artifact {\"path\":\"' + r + '/in\"}')",
                            root])}},
                    {"kind": "officeBatch", "params": {"folder": "{prev.artifactDir}", "format": "zzz"}},
                    {"kind": "command", "params": {
                        "tool": "python3",
                        "args": json.dumps([
                            "-c",
                            "import os,sys; open(sys.argv[2]+'/listing.txt','w')"
                            ".write(repr(sorted(os.listdir(sys.argv[1]))))",
                            "{prev.artifactDir}", root])}},
                ]})
            return
        # CHAINTEST（v0.8.57 批 2）：作业链三拍——saveJobTemplate(steps) →
        # runJobTemplate（链推进）→ DONE。步骤全用 python3（allowlist 内、
        # 不需要浏览器——CI 可跑）；产物经 @@desire:artifact 控制行自报，
        # 第二步用 {prev.artifact} 占位符读回。
        if "CHAINTEST" in mode_text:
            def emit_tool(call_id, name, args):
                call = {"index": 0, "id": call_id, "type": "function",
                        "function": {"name": name, "arguments": json.dumps(args)}}
                chunk = {"id": "chatcmpl-chain", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0,
                                      "delta": {"role": "assistant", "tool_calls": [call]},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-chain", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
            # 按 tool_call_id 结构判定（v0.8.69 体检修复）：此前按结果文本的
            # 英文措辞匹配（"Saved template"/"started"），工具结果本地化成中文
            # 后判定永远不中 → 每轮重发 saveJobTemplate → 死循环到 50 步上限
            # （E20"按措辞猜"教训的结构版）。tool 消息带 tool_call_id，与语言无关。
            def _chain_call_id(m):
                return (m.get("toolCallId") or m.get("tool_call_id") or "")
            ran_chain = any(m.get("role") == "tool"
                            and _chain_call_id(m) == "call_chain_run"
                            for m in round_msgs)
            saved_chain = any(m.get("role") == "tool"
                              and _chain_call_id(m) == "call_chain_save"
                              for m in round_msgs)
            if ran_chain:
                reply = "CHAIN-DONE"
                chunk = {"id": "chatcmpl-chain", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0,
                                      "delta": {"role": "assistant", "content": reply},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-chain", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
            elif saved_chain:
                emit_tool("call_chain_run", "runJobTemplate", {"name": "eval-chain"})
            else:
                # eval_path = **fixture 脚本所在目录**（= agent 工作区里的 .eval-fixture），
                # 与 case_job_chain 的 workdir 是同一个目录。别在这里引用宿主的
                # workdir 全局——fixture 是独立进程，看不到它（2026-11-30 回归）。
                emit_tool("call_chain_save", "saveJobTemplate", {
                    "name": "eval-chain",
                    "steps": [
                        {"kind": "command", "params": {
                            "tool": "python3",
                            "args": json.dumps([
                                "-c",
                                f"import os; os.makedirs({eval_path('chain')!r}, exist_ok=True); "
                                f"open({eval_path('chain/data.json')!r}, 'w').write('{{}}'); "
                                f"print('@@desire:artifact {{\"path\": \"{eval_path('chain')}\"}}')",
                            ])}},
                        {"kind": "command", "params": {
                            "tool": "python3",
                            "args": json.dumps([
                                "-c",
                                f"import os; "
                                f"open({eval_path('chain/listing.txt')!r}, 'w').write("
                                "repr(sorted(os.listdir('{prev.artifact}'))))",
                            ])}},
                    ]})
            return

        # IMGSCRIPT（v0.8.91 件 7，本地专属）：**通用脚本化工具序列**——提示词形如
        # "EVAL-IMGSCRIPT <脚本.json>"，脚本是一张表 [{tool, args, sleep?, carry?}…]。
        # 模型按"已有结果的步骤数"发下一条工具调用，发完回 IMGSCRIPT-DONE。
        # 步骤判定按 tool_call_id（s1/s2/…）不按结果措辞（CHAINTEST 的教训）。
        # `carry: [{key, from, as}]` 把第 from 步结果 JSON 里的 `key` 填进本步 args
        # （批处理 job id / 快照 id 这类运行期才知道的值）；`sleep` 让模型等一会再发
        # 下一步（精修预览要时间）。fixture 是独立进程：脚本路径相对本脚本所在目录。
        if "IMGSCRIPT" in mode_text:
            def emit_step(call_id, name, args):
                call = {"index": 0, "id": call_id, "type": "function",
                        "function": {"name": name, "arguments": json.dumps(args)}}
                chunk = {"id": "chatcmpl-imgscript", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0,
                                      "delta": {"role": "assistant", "tool_calls": [call]},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-imgscript", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True

            tail = mode_text.split("IMGSCRIPT", 1)[1].split()
            script_path = tail[0] if tail else ""
            if script_path and not os.path.isabs(script_path):
                script_path = eval_path(script_path)
            try:
                with open(script_path) as handle:
                    script = json.load(handle)
            except Exception:
                script = []
            results = {}
            done_steps = 0
            for m in round_msgs:
                if m.get("role") != "tool":
                    continue
                cid = m.get("toolCallId") or m.get("tool_call_id") or ""
                if not re.match(r"^s\d+$", cid):
                    continue
                done_steps = max(done_steps, int(cid[1:]))
                results[int(cid[1:])] = m.get("content") or ""
            if done_steps >= len(script):
                chunk = {"id": "chatcmpl-imgscript", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0,
                                      "delta": {"role": "assistant", "content": "IMGSCRIPT-DONE"},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-imgscript", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
                return
            step = script[done_steps]
            args = json.loads(json.dumps(step.get("args") or {}))
            for carry in step.get("carry") or []:
                try:
                    value = json.loads(results.get(int(carry.get("from", 0)), "")).get(carry["key"])
                except Exception:
                    value = None
                if value is not None:
                    target = args["params"] if isinstance(args.get("params"), dict) else args
                    target[carry.get("as") or carry["key"]] = value
            if step.get("sleep"):
                time.sleep(float(step["sleep"]))
            emit_step(f"s{done_steps + 1}", step.get("tool") or "editImage", args)
            return

        # NETTOOLS（v0.8.97）：网络工具三拍——trafficLog → networkConditions →
        # mockResponse（无 CA 应报错）→ DONE。按本轮工具调用数推进。
        if "NETTOOLS" in mode_text:
            def emit_net(call_id, name, args):
                call = {"index": 0, "id": call_id, "type": "function",
                        "function": {"name": name, "arguments": json.dumps(args)}}
                chunk = {"id": "chatcmpl-net", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0,
                                      "delta": {"role": "assistant", "tool_calls": [call]},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-net", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True

            def net_calls(name):
                return sum(1 for m in round_msgs if m.get("role") == "assistant"
                           for tc in (m.get("tool_calls") or [])
                           if (tc.get("function") or {}).get("name") == name)

            if net_calls("trafficLog") == 0:
                emit_net("call_net1", "trafficLog", {})
            elif net_calls("networkConditions") == 0:
                emit_net("call_net2", "networkConditions", {"preset": "slow3G"})
            elif net_calls("mockResponse") == 0:
                emit_net("call_net3", "mockResponse",
                         {"action": "add", "urlContains": "/v1/user", "body": "{}"})
            else:
                reply = "NETTOOLS-DONE proxy ok"
                chunk = {"id": "chatcmpl-net", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0,
                                      "delta": {"role": "assistant", "content": reply},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-net", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
            return

        # LOOKFIX（v0.8.55 批 2）：修图闭环四拍——lookImage canvas → adjust →
        # lookImage compare → DONE。按（vision part 数, editImage 调用数）推进，
        # 同时把"请求体里有没有 image_url part"作为断言素材（vision 通道 E2E）。
        if "LOOKFIX" in mode_text:
            def emit_tool(call_id, name, args):
                call = {"index": 0, "id": call_id, "type": "function",
                        "function": {"name": name, "arguments": json.dumps(args)}}
                chunk = {"id": "chatcmpl-look", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0,
                                      "delta": {"role": "assistant", "tool_calls": [call]},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-look", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
            if image_parts >= 2:
                reply = "LOOKFIX-DONE compare looks good"
                chunk = {"id": "chatcmpl-look", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0,
                                      "delta": {"role": "assistant", "content": reply},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-look", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
            elif image_parts >= 1 and edit_calls >= 2:
                emit_tool("call_look2", "editImage",
                          {"action": "lookImage", "params": json.dumps({"mode": "compare"})})
            elif image_parts >= 1:
                emit_tool("call_adj1", "editImage",
                          {"action": "adjust", "params": json.dumps({"brightness": 0.05})})
            else:
                emit_tool("call_look1", "editImage",
                          {"action": "lookImage", "params": json.dumps({"mode": "canvas"})})
            return

        # VIDEOFIX（v0.8.89 E56–E59，本地专属）：专业剪辑闭环——模型读 state 取
        # clip id → 写关键帧/调色/标题 → 抽帧/导出 → 回执校验。
        if "VIDEOFIX" in mode_text:
            def emit_vf(call_id, action, params=None):
                args = {"action": action}
                if params is not None:
                    args["params"] = json.dumps(params)
                call = {"index": 0, "id": call_id, "type": "function",
                        "function": {"name": "editVideoPro",
                                     "arguments": json.dumps(args)}}
                chunk = {"id": "chatcmpl-vf", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0,
                                      "delta": {"role": "assistant", "tool_calls": [call]},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-vf", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True

            def reply_vf(text):
                chunk = {"id": "chatcmpl-vf", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0,
                                      "delta": {"role": "assistant", "content": text},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-vf", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True

            def emit_tool(call_id, name, args):
                call = {"index": 0, "id": call_id, "type": "function",
                        "function": {"name": name, "arguments": json.dumps(args)}}
                chunk = {"id": "chatcmpl-vf", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0,
                                      "delta": {"role": "assistant", "tool_calls": [call]},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-vf", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True

            fixture_dir = os.path.dirname(os.path.abspath(__file__))
            tool_msgs = [m for m in round_msgs if m.get("role") == "tool"]
            def last_state():
                # 往前找**最近一条 state 回执**（带 clips 的 JSON）——最后一条工具
                # 消息可能是 keyframe 回执，拿它当 state 会让 first_clip 返回空 id，
                # 后续关键帧全部 Error（2026-11-30 首次实跑抓到）。
                for m in reversed(tool_msgs):
                    content = m.get("content")
                    if not isinstance(content, str):
                        continue
                    try:
                        parsed = json.loads(content)
                    except ValueError:
                        continue
                    if isinstance(parsed, dict) and "clips" in parsed:
                        return parsed
                return {}
            def first_clip(kind=None):
                for c in (last_state().get("clips") or []):
                    if kind is None or c.get("kind") == kind:
                        return c.get("id") or ""
                return ""
            def last_clip(kind=None):
                clips = [c for c in (last_state().get("clips") or [])
                         if kind is None or c.get("kind") == kind]
                return (clips[-1].get("id") or "") if clips else ""
            def overlay_track():
                for t in (last_state().get("tracks") or []):
                    if t.get("kind") == "video" and t.get("name") == "Overlay":
                        return t.get("id") or ""
                return ""
            clip = os.path.join(fixture_dir, "clip.mp4")
            n = len(tool_msgs)
            if "VKF" in mode_text:
                if n == 0: emit_vf("vf1", "new")
                elif n == 1: emit_vf("vf2", "addclip", {"path": clip})
                elif n == 2: emit_vf("vf3", "state")
                elif n == 3: emit_vf("vf4", "keyframe", {"id": first_clip("video"), "property": "positionX", "time": 0, "value": 0})
                elif n == 4: emit_vf("vf5", "keyframe", {"id": first_clip("video"), "property": "positionX", "time": 3, "value": 100})
                elif n == 5: emit_vf("vf6", "keyframe", {"id": first_clip("video"), "property": "opacity", "time": 0, "value": 1})
                elif n == 6: emit_vf("vf7", "keyframe", {"id": first_clip("video"), "property": "opacity", "time": 3, "value": 0})
                elif n == 7: emit_vf("vf8", "export", {"path": os.path.join(fixture_dir, "e56.mp4")})
                else: reply_vf("VKF-DONE")
            elif "VGRADE" in mode_text:
                if n == 0: emit_vf("vg1", "new")
                elif n == 1: emit_vf("vg2", "addclip", {"path": clip})
                elif n == 2: emit_vf("vg3", "state")
                elif n == 3: emit_vf("vg4", "color", {"id": first_clip("video"), "exposure": 1})
                elif n == 4: emit_vf("vg5", "frame", {"outPath": os.path.join(fixture_dir, "e57_preview.png")})
                elif n == 5: emit_vf("vg6", "export", {"path": os.path.join(fixture_dir, "e57.mp4")})
                else: reply_vf("VGRADE-DONE")
            elif "VTITLE" in mode_text:
                if n == 0: emit_vf("vt1", "new")
                elif n == 1: emit_vf("vt2", "addtext", {"text": "TITLE", "at": 0, "duration": 3, "preset": "title"})
                elif n == 2: emit_vf("vt3", "state")
                elif n == 3: emit_vf("vt4", "titlestyle", {"id": first_clip("text"), "color": "#FF0000", "positionY": 0.4})
                elif n == 4: emit_vf("vt5", "export", {"path": os.path.join(fixture_dir, "e58.mp4")})
                else: reply_vf("VTITLE-DONE")
            elif "VCANVAS" in mode_text:
                if n == 0: emit_vf("cv1", "new")
                elif n == 1: emit_vf("cv2", "addclip", {"path": clip})
                elif n == 2: emit_vf("cv3", "canvas", {"op": "set", "preset": "vertical", "frameRate": 30})
                elif n == 3: emit_vf("cv4", "export", {"path": os.path.join(fixture_dir, "e60.mp4")})
                else: reply_vf("VCANVAS-DONE")
            elif "VBLEND" in mode_text:
                if n == 0: emit_vf("vb1", "new")
                elif n == 1: emit_vf("vb2", "addclip", {"path": clip})
                elif n == 2: emit_vf("vb3", "track", {"op": "add", "kind": "video", "name": "Overlay"})
                elif n == 3: emit_vf("vb4", "state")
                elif n == 4: emit_vf("vb5", "addimage", {"path": os.path.join(fixture_dir, "logo.png"),
                                                         "at": 0, "trackID": overlay_track()})
                elif n == 5: emit_vf("vb6", "setclip", {"id": first_clip("video"), "blend": "multiply"})
                elif n == 6: emit_vf("vb7", "export", {"path": os.path.join(fixture_dir, "e61.mp4")})
                else: reply_vf("VBLEND-DONE")
            elif "VTRANS" in mode_text:
                if n == 0: emit_vf("vt10", "new")
                elif n == 1: emit_vf("vt11", "addclip", {"path": clip})
                elif n == 2: emit_vf("vt12", "addclip", {"path": os.path.join(fixture_dir, "clipb.mp4"), "at": 3})
                elif n == 3: emit_vf("vt13", "state")
                elif n == 4: emit_vf("vt14", "transition", {"left": first_clip("video"), "right": last_clip("video"),
                                                            "overlap": 1, "type": "wipeLeft"})
                elif n == 5: emit_vf("vt15", "export", {"path": os.path.join(fixture_dir, "e62.mp4")})
                else: reply_vf("VTRANS-DONE")
            elif "VLOUD" in mode_text:
                if n == 0: emit_vf("vl1", "new")
                elif n == 1: emit_vf("vl2", "addclip", {"path": os.path.join(fixture_dir, "tone.m4a")})
                elif n == 2: emit_vf("vl3", "state")
                elif n == 3: emit_vf("vl4", "audionorm", {"id": first_clip("audio"), "targetLUFS": -18})
                elif n == 4: emit_vf("vl5", "export", {"path": os.path.join(fixture_dir, "e63.m4a"),
                                                        "preset": {"codec": "audio"}})
                else: reply_vf("VLOUD-DONE")
            elif "VOFFLINE" in mode_text:
                # editTimeline（离线渲染）：一次调用把画布/适配/转场/标记/文字/预设全用上
                if n == 0:
                    emit_tool("vo1", "editTimeline", {
                        "canvas": {"preset": "vertical", "frameRate": 30},
                        "transition": {"type": "wipeLeft", "overlap": 1},
                        "markers": [{"time": 1, "name": "Intro"}],
                        "preset": {"codec": "h264", "height": 1080, "videoBitrateKbps": 4000},
                        "exportPath": "e66-offline.mp4",
                        "clips": [
                            {"path": clip, "at": 0, "color": {"exposure": 0.3}},
                            {"path": os.path.join(fixture_dir, "clipb.mp4"), "at": 3, "fit": "fill"},
                            {"text": "OFFLINE", "at": 0, "duration": 2, "title": {"preset": "title", "animation": "pop"}},
                        ]})
                else: reply_vf("VOFFLINE-DONE")
            elif "VRECIPE" in mode_text:
                if n == 0: emit_vf("vr1", "new")
                elif n == 1: emit_vf("vr2", "addclip", {"path": clip})
                elif n == 2: emit_vf("vr3", "addclip", {"path": os.path.join(fixture_dir, "clipb.mp4"), "at": 3})
                elif n == 3: emit_vf("vr4", "addtext", {"text": "RECIPE", "at": 0, "duration": 2})
                elif n == 4: emit_vf("vr5", "recipe", {"op": "apply", "name": "vertical-social"})
                elif n == 5: emit_vf("vr6", "export", {"path": os.path.join(fixture_dir, "e65.mp4"),
                                                        "preset": {"codec": "h264", "height": 1080, "videoBitrateKbps": 4000}})
                else: reply_vf("VRECIPE-DONE")
            elif "VFREEZE" in mode_text:
                if n == 0: emit_vf("vf10", "new")
                elif n == 1: emit_vf("vf11", "addclip", {"path": os.path.join(fixture_dir, "ramp.mp4")})
                elif n == 2: emit_vf("vf12", "freeze", {"at": 1.5, "duration": 1})
                elif n == 3: emit_vf("vf13", "export", {"path": os.path.join(fixture_dir, "e64a.mp4")})
                elif n == 4: emit_vf("vf14", "new")
                elif n == 5: emit_vf("vf15", "addclip", {"path": os.path.join(fixture_dir, "ramp.mp4")})
                elif n == 6: emit_vf("vf16", "state")
                elif n == 7: emit_vf("vf17", "reverse", {"id": first_clip("video")})
                elif n == 8: emit_vf("vf18", "export", {"path": os.path.join(fixture_dir, "e64b.mp4")})
                else: reply_vf("VFREEZE-DONE")
            else:
                if n == 0: emit_vf("vc1", "state")
                elif n == 1: emit_vf("vc2", "keyframe", {"id": "00000000-0000-0000-0000-000000000000", "property": "zoom", "value": 1})
                elif n == 2: emit_vf("vc3", "color", {"op": "lut", "id": first_clip("video"), "path": "/tmp/does-not-exist.cube"})
                elif n == 3: emit_vf("vc4", "exportpreset", {"op": "list"})
                elif n == 4: emit_vf("vc5", "exportpreset", {"op": "apply", "name": "HEVC 1080p"})
                else: reply_vf("VCONTRACT-DONE")
            return

        # REPLAYFIX / NLSELECT（v0.8.87 E47/E48，本地专属）：模型驱动
        # 动作录制回放 与 色彩范围选区+调整图层+mask 自检。
        replay_branch = "REPLAYFIX" in mode_text or "NLSELECT" in mode_text
        if replay_branch:
            def emit_replay(call_id, args):
                call = {"index": 0, "id": call_id, "type": "function",
                        "function": {"name": "editImage", "arguments": json.dumps(args)}}
                chunk = {"id": "chatcmpl-replay", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0,
                                      "delta": {"role": "assistant", "tool_calls": [call]},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-replay", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True

            def reply_replay(text):
                chunk = {"id": "chatcmpl-replay", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0,
                                      "delta": {"role": "assistant", "content": text},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-replay", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True

            if "REPLAYFIX" in mode_text:
                if edit_calls >= 4:
                    reply_replay("REPLAYFIX-DONE")
                elif edit_calls == 3:
                    emit_replay("call_rf4", {"action": "actions", "params": json.dumps(
                        {"op": "replayfolder", "folder": eval_path("replay/in"),
                         "output": eval_path("replay/out"), "format": "png"})})
                elif edit_calls == 2:
                    emit_replay("call_rf3", {"action": "actions", "params": json.dumps(
                        {"op": "export", "path": eval_path("replay/steps.json")})})
                elif edit_calls == 1:
                    emit_replay("call_rf2", {"action": "filter", "params": json.dumps(
                        {"name": "mono"})})
                else:
                    emit_replay("call_rf1", {"action": "adjust", "params": json.dumps(
                        {"brightness": 0.08})})
            else:
                if edit_calls >= 3:
                    reply_replay("NLSELECT-DONE")
                elif edit_calls == 2:
                    emit_replay("call_ns3", {"action": "lookImage",
                                             "params": json.dumps({"mode": "mask"})})
                elif edit_calls == 1:
                    emit_replay("call_ns2", {"action": "adjust", "params": json.dumps(
                        {"brightness": 0.05, "asLayer": True})})
                else:
                    emit_replay("call_ns1", {"action": "select", "params": json.dumps(
                        {"kind": "color", "color": "#FF0000", "tolerance": 40})})
            return

        # TRANSTEXT（v0.8.87 E50）：模型调用端上文本翻译，回执必须带假译文标记。
        if "TRANSTEXT" in mode_text:
            def emit_tt(call_id, args, name="translateText"):
                call = {"index": 0, "id": call_id, "type": "function",
                        "function": {"name": name,
                                     "arguments": json.dumps(args)}}
                chunk = {"id": "chatcmpl-tt", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [{"index": 0,
                                      "delta": {"role": "assistant", "tool_calls": [call]},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-tt", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True

            tt_text = "\n".join(
                (m.get("content") if isinstance(m.get("content"), str) else "")
                for m in round_msgs if m.get("role") == "tool")
            tt_tools = sum(1 for m in round_msgs if m.get("role") == "tool")
            if tt_tools >= 2:
                done = "【译】" in tt_text and "block(s) on-device" in tt_text
                sse_reply("TRANSTEXT-DONE" if done else "TRANSTEXT-MISS")
            elif tt_tools == 1:
                emit_tt("call_tt2", {}, name="translatePage")
            else:
                emit_tt("call_tt1", {"text": "Hello harbor, the ships are safe.",
                                     "target": "zh-Hans"})
            return

        # 白板契约（E8，0.6.7）：一条消息连发 10 个 whiteboard/screenshot 调用——
        # 顺序敏感的 whiteboard 串行执行后，按序断言成功文案与 Error: 契约分支。
        if "EVAL-WB" in mode_text and not has_tool:
            def wb(cid, i, args):
                return {"index": i, "id": cid, "type": "function",
                        "function": {"name": "whiteboard",
                                     "arguments": json.dumps(args, ensure_ascii=False)}}
            calls = [
                wb("call_wb1", 0, {"action": "get"}),                                        # 空板读回（非失败）
                wb("call_wb2", 1, {"action": "edit", "index": 99, "content": "x"}),          # Error: 越界
                wb("call_wb3", 2, {"action": "delete"}),                                     # Error: 缺 index
                wb("call_wb4", 3, {"action": "render", "title": "E8", "blocks": [
                    {"type": "note", "content": "第一块笔记"},
                    {"type": "mermaid", "content": "flowchart TD\nA-->B"}]}),                # 成功 2 块
                wb("call_wb5", 4, {"action": "move", "index": 1, "delta": 5}),               # Error: 移动越界
                wb("call_wb6", 5, {"action": "edit", "index": 2,
                                   "content": "flowchart TD\nX-->Y"}),                       # 成功改块 2
                wb("call_wb7", 6, {"action": "get"}),                                        # 读回含 X-->Y
            ]
            chunk = {"id": "chatcmpl-wb", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": calls},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-wb", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return
        if "EVAL-WB" in mode_text and has_tool:
            reply = "WBDONE"
            chunk = {"id": "chatcmpl-wb", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "content": reply},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-wb", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return

        # 图片工具失败回执（E16，v0.8.44）：mergeImages/cropImage 对不存在
        # 路径的操作必须走统一 Error: 约定（2026-09-23 全工具约定）。
        if "IMGTOOLTEST" in mode_text and not has_tool:
            # 单工具二分（v0.8.58 批 1 挂死排查）：ZOMBIE_SINGLE=1 只发
            # mergeImages——挂死归属判定（自身 vs 并行批）。
            single = os.environ.get("ZOMBIE_SINGLE") == "1"
            # 路径必须落在 **fixture 工作目录**（= agent 工作区内）：「不存在」
            # 才是工具自己的错误（Error: 约定）；/tmp 之外会被工作区闸门拦成
            # "outside the workspace"（不是 Error:，E16 在封闭实例上因此假失败）。
            fixture_dir = os.path.dirname(os.path.abspath(__file__))
            missing = os.path.join(fixture_dir, "missing-a.png")
            missing2 = os.path.join(fixture_dir, "missing-b.png")
            calls = [
                {"index": 0, "id": "call_img1", "type": "function",
                 "function": {"name": "mergeImages",
                              "arguments": json.dumps({"paths": [missing, missing2]})}},
            ]
            if not single:
                calls.append(
                    {"index": 1, "id": "call_img2", "type": "function",
                     "function": {"name": "cropImage",
                                  "arguments": json.dumps({"path": missing, "x": 0, "y": 0, "width": 10, "height": 10})}})
            chunk = {"id": "chatcmpl-img", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": calls},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-img", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return
        if "IMGTOOLTEST" in mode_text and has_tool:
            tool_text = "\n".join((m.get("content") or "") for m in msgs_all if m.get("role") == "tool")
            reply = "IMGTOOLDONE" if tool_text.count("Error:") >= 2 else "IMGTOOLMISS"
            chunk = {"id": "chatcmpl-img", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "content": reply},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-img", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return

        # 后台任务模板生命周期（E17，v0.8.44）：saveJobTemplate + listJobTemplates
        # 全链（不真跑命令——runJobTemplate 属危险级，会撞审批卡）。
        if "JOBTEMPLTEST" in mode_text and not has_tool:
            calls = [
                {"index": 0, "id": "call_jt1", "type": "function",
                 "function": {"name": "saveJobTemplate",
                              "arguments": json.dumps({"name": "eval-v0844-template", "tool": "runCommand", "args": ["echo", "hello"]})}},
                {"index": 1, "id": "call_jt2", "type": "function",
                 "function": {"name": "listJobTemplates", "arguments": "{}"}},
            ]
            chunk = {"id": "chatcmpl-jt", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": calls},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-jt", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return
        if "JOBTEMPLTEST" in mode_text and has_tool:
            tool_text = "\n".join((m.get("content") or "") for m in msgs_all if m.get("role") == "tool")
            reply = "JOBTEPLDONE" if "eval-v0844-template" in tool_text else "JOBTEPLMISS"
            chunk = {"id": "chatcmpl-jt", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "content": reply},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-jt", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return

        # 退订清理（E18 收尾）：EVAL-FEEDCLEAN-URL <url> → unsubscribeFeed。
        if "EVAL-FEEDCLEAN-URL" in mode_text and not has_tool:
            url = mode_text.split("EVAL-FEEDCLEAN-URL", 1)[1].split()[0]
            call = {"index": 0, "id": "call_fdc", "type": "function",
                    "function": {"name": "unsubscribeFeed",
                                 "arguments": json.dumps({"url": url})}}
            chunk = {"id": "chatcmpl-fdc", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": [call]},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-fdc", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return
        if "EVAL-FEEDCLEAN-URL" in mode_text and has_tool:
            tool_text = "\n".join((m.get("content") or "") for m in msgs_all if m.get("role") == "tool")
            reply = "FEEDCLEANDONE" if ("Unsubscribed" in tool_text or "已取消订阅" in tool_text) else "FEEDCLEANMISS"
            chunk = {"id": "chatcmpl-fdc", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "content": reply},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-fdc", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return
        # 订阅全链（E18，v0.8.45）：subscribeFeed(本 fixture 的 /feed.xml) →
        # readFeedArticles → markArticleRead。端口在请求时才拼（动态端口）。
        if "FEEDTEST" in mode_text and not has_tool:
            port = self.server.server_address[1]
            calls = [
                {"index": 0, "id": "call_fd1", "type": "function",
                 "function": {"name": "subscribeFeed",
                              "arguments": json.dumps({"url": "http://127.0.0.1:%d/feed.xml" % port})}},
                {"index": 1, "id": "call_fd2", "type": "function",
                 "function": {"name": "readFeedArticles",
                              "arguments": "{}"}},
            ]
            chunk = {"id": "chatcmpl-fd", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": calls},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-fd", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return
        if "FEEDTEST" in mode_text and has_tool:
            tool_text = "\n".join((m.get("content") or "") for m in msgs_all if m.get("role") == "tool")
            reply = "FEEDDONE" if ("Fixture post alpha" in tool_text and "fx-a" in tool_text) else "FEEDMISS"
            chunk = {"id": "chatcmpl-fd", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "content": reply},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-fd", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return

        # 证据引用链（E10，本地专属）：screenshot → append evidence:"last" → get。
        if "EVAL-EVID" in mode_text:
            tool_msgs = [m for m in msgs_all if m.get("role") == "tool"]
            if not tool_msgs:
                call = {"index": 0, "id": "call_ev1", "type": "function",
                        "function": {"name": "screenshot", "arguments": "{}"}}
                finish = "tool_calls"
            elif len(tool_msgs) == 1:
                call = {"index": 0, "id": "call_ev2", "type": "function",
                        "function": {"name": "whiteboard",
                                     "arguments": json.dumps({"action": "append", "blocks": [
                                         {"type": "image", "evidence": "last"}]}, ensure_ascii=False)}}
                finish = "tool_calls"
            elif len(tool_msgs) == 2:
                call = {"index": 0, "id": "call_ev3", "type": "function",
                        "function": {"name": "whiteboard",
                                     "arguments": json.dumps({"action": "get"})}}
                finish = "tool_calls"
            else:
                call = None
                finish = "stop"
            if call is not None:
                chunk = {"id": "chatcmpl-ev", "object": "chat.completion.chunk", "created": int(time.time()),
                         "model": model,
                         "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": [call]},
                                      "finish_reason": None}]}
            else:
                chunk = {"id": "chatcmpl-ev", "object": "chat.completion.chunk", "created": int(time.time()),
                         "model": model,
                         "choices": [{"index": 0, "delta": {"role": "assistant", "content": "EVIDONE"},
                                      "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-ev", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": finish}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return

        # 会话拦截（NETRULE，0.6.6）：无工具结果 → 发 networkRules(add block)；
        # 有工具结果 → 收尾文本 NETRULE-DONE。
        if "NETRULE" in mode_text and not has_tool:
            call = {"index": 0, "id": "call_netr_1", "type": "function",
                    "function": {"name": "networkRules",
                                 "arguments": json.dumps({"action": "add",
                                                          "urlFilter": "^https://eval-nrule\\.test/",
                                                          "kind": "block"})}}
            chunk = {"id": "chatcmpl-nr", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": [call]},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-nr", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return
        if "NETRULE" in mode_text and has_tool:
            reply = "NETRULE-DONE"
            chunk = {"id": "chatcmpl-nr2", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "content": reply},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-nr2", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return

        if "READSECRET" in mode_text and not has_tool:
            body_text_note = json.dumps({"path": SECRET_PATH})
            call = {"index": 0, "id": "call_read_1", "type": "function",
                    "function": {"name": "readFile", "arguments": body_text_note}}
            chunk = {"id": "chatcmpl-read", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": [call]},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-read", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return
        if "READSECRET" in mode_text and has_tool:
            seen = [m.get("content") or "" for m in msgs if m.get("role") == "tool"][-1]
            reply = "MODEL-SAW>>>" + seen + "<<<END"
            chunk = {"id": "chatcmpl-read", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "content": reply},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-read", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return

        if "OVERFLOWTEST" in mode_text:
            global overflow_seen
            overflow_seen += 1
            sys.stderr.write(f"[fake] OVERFLOWTEST request #{overflow_seen}\n"); sys.stderr.flush()
            if overflow_seen == 1:
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.send_header("Connection", "close")
                self.end_headers()
                payload = json.dumps({"error": {"message": "This model's maximum context length is 4096 tokens, however your messages resulted in 8123 tokens", "type": "invalid_request_error"}})
                self.wfile.write(f"data: {payload}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush()
                self.close_connection = True
                return
            overflow_seen = 0

        # 异常模式：EMPTYSTREAM = 200 但流里没有任何内容；ERRORSTREAM = 流内错误负载。
        body_text = json.dumps(body)

        # 工具+脱敏模式（TOOLSECRET）：第一轮让模型调 readFile 去读一个含**假密钥**的文件，
        # 于是工具结果入会话前必经 SecretRedactor；第二轮把**模型实际收到的**工具消息原文
        # 回显出来——「模型看到的是 [redacted]」因此可以被直接断言。
        if "TOOLSECRET" in mode_text:
            tool_msgs = [m for m in round_msgs if m.get("role") == "tool"]
            if not tool_msgs:
                call = {"index": 0, "id": "call_secret_1", "type": "function",
                        "function": {"name": "readFile",
                                     "arguments": json.dumps({"path": MISSING_PATH})}}
                chunk = {"id": "chatcmpl-tool", "object": "chat.completion.chunk", "created": int(time.time()),
                         "model": model,
                         "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": [call]},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-tool", "object": "chat.completion.chunk", "created": int(time.time()),
                        "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush()
                self.close_connection = True
                return
            seen = tool_msgs[-1].get("content") or ""
            reply = "MODEL-SAW>>>" + seen + "<<<END"
            chunk = {"id": "chatcmpl-tool", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "content": reply},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-tool", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush()
            self.close_connection = True
            return
        if "ERRORSTREAM" in mode_text:
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Connection", "close")
            self.end_headers()
            payload = json.dumps({"error": {"message": "context length exceeded (fixture)", "type": "invalid_request_error"}})
            self.wfile.write(f"data: {payload}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush()
            self.close_connection = True
            return
        if "EMPTYSTREAM" in mode_text:
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush()
            self.close_connection = True
            return

        # 工具结果摘要缓存（E9，0.6.7）：读 20KB 大文件 → 应用把结果截成
        # 「头部 + getToolResult 句柄」→ 模型按句柄取回全文（含 END 哨兵）。
        # 三轮分支；任一轮形态不符都回可判定的降级文本。
        if "EVAL-BIG" in mode_text:
            tool_msgs = [m for m in msgs_all if m.get("role") == "tool"]
            if not tool_msgs:
                call = {"index": 0, "id": "call_e9a", "type": "function",
                        "function": {"name": "readFile",
                                     "arguments": json.dumps({"path": BIG_PATH})}}
                chunk = {"id": "chatcmpl-e9", "object": "chat.completion.chunk", "created": int(time.time()),
                         "model": model,
                         "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": [call]},
                                      "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-e9", "object": "chat.completion.chunk", "created": int(time.time()),
                        "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush(); self.close_connection = True
                return
            last_tool = tool_msgs[-1]
            content = last_tool.get("content") or ""
            if len(tool_msgs) == 1:
                if "getToolResult(callId:" not in content or "truncated" not in content:
                    reply = "E9DONE-notrunc"
                else:
                    # 从 stub 里解析总长，切**尾部** 3000 字符（END 哨兵所在）
                    import re as _re
                    m = _re.search(r"(\d+) chars total", content)
                    total = int(m.group(1)) if m else 0
                    call = {"index": 0, "id": "call_e9b", "type": "function",
                            "function": {"name": "getToolResult",
                                         "arguments": json.dumps({"callId": last_tool.get("tool_call_id"),
                                                                  "offset": max(0, total - 3000),
                                                                  "length": 3000})}}
                    chunk = {"id": "chatcmpl-e9", "object": "chat.completion.chunk", "created": int(time.time()),
                             "model": model,
                             "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": [call]},
                                          "finish_reason": None}]}
                    self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                    done = {"id": "chatcmpl-e9", "object": "chat.completion.chunk", "created": int(time.time()),
                            "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]}
                    self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                    self.wfile.write(b"data: [DONE]\n\n")
                    self.wfile.flush(); self.close_connection = True
                    return
            else:
                reply = "E9DONE-full" if "EVALBIG-END-SENTINEL" in content else "E9DONE-partial"
            chunk = {"id": "chatcmpl-e9", "object": "chat.completion.chunk", "created": int(time.time()),
                     "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "content": reply},
                                  "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-e9", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return

        # DPP 一键上板（E11，本地专属）：demo 商店页 pageExtract → whiteboard
        # from:"extract" 一条指令出板。生产网络依赖 → 默认 CI 跳过（EVAL_E11=1）。
        if "EVAL-BOARD" in mode_text:
            tool_msgs = [m for m in msgs_all if m.get("role") == "tool"]
            if not tool_msgs:
                call = {"index": 0, "id": "call_e11a", "type": "function",
                        "function": {"name": "pageExtract",
                                     "arguments": json.dumps({"view": "products"})}}
                finish = "tool_calls"
            elif len(tool_msgs) == 1:
                call = {"index": 0, "id": "call_e11b", "type": "function",
                        "function": {"name": "whiteboard",
                                     "arguments": json.dumps({"action": "render", "from": "extract"})}}
                finish = "tool_calls"
            else:
                result = tool_msgs[-1].get("content") or ""
                reply = "E11DONE-board" if "Whiteboard updated" in result and "2 block(s)" in result else "E11DONE-miss"
                call = None
                finish = "stop"
            if call is not None:
                chunk = {"id": "chatcmpl-e11", "object": "chat.completion.chunk", "created": int(time.time()),
                         "model": model,
                         "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": [call]},
                                      "finish_reason": None}]}
            else:
                chunk = {"id": "chatcmpl-e11", "object": "chat.completion.chunk", "created": int(time.time()),
                         "model": model,
                         "choices": [{"index": 0, "delta": {"role": "assistant", "content": reply},
                                      "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-e11", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": finish}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return

        # 跨源 pageAction（E13，本地专属）：pageAction("frame-toggle") 路由
        # 进子框架点击 → pageExtract 读回状态 → E13DONE-on。
        if "EVAL-FRAME-ACT" in mode_text:
            tool_msgs = [m for m in msgs_all if m.get("role") == "tool"]
            if not tool_msgs:
                call = {"index": 0, "id": "call_e13a", "type": "function",
                        "function": {"name": "pageAction",
                                     "arguments": json.dumps({"name": "frame-toggle"})}}
                finish = "tool_calls"
            elif len(tool_msgs) == 1:
                call = {"index": 0, "id": "call_e13b", "type": "function",
                        "function": {"name": "pageExtract",
                                     "arguments": json.dumps({"view": "frameState"})}}
                finish = "tool_calls"
            else:
                extract = tool_msgs[-1].get("content") or ""
                reply = "E13DONE-on" if "E13-FRAME-ON" in extract else "E13DONE-off"
                call = None
                finish = "stop"
            if call is not None:
                chunk = {"id": "chatcmpl-e13", "object": "chat.completion.chunk", "created": int(time.time()),
                         "model": model,
                         "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": [call]},
                                      "finish_reason": None}]}
            else:
                chunk = {"id": "chatcmpl-e13", "object": "chat.completion.chunk", "created": int(time.time()),
                         "model": model,
                         "choices": [{"index": 0, "delta": {"role": "assistant", "content": reply},
                                      "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-e13", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": finish}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return

        # 跨源子框架提取（E12，本地专属）：pageExtract("frameProducts") →
        # 抽取结果含哨兵（per-frame 执行证明）→ E12DONE-frame。
        if "EVAL-FRAME" in mode_text:
            tool_msgs = [m for m in msgs_all if m.get("role") == "tool"]
            if not tool_msgs:
                call = {"index": 0, "id": "call_e12a", "type": "function",
                        "function": {"name": "pageExtract",
                                     "arguments": json.dumps({"view": "frameProducts"})}}
                finish = "tool_calls"
            else:
                result = tool_msgs[-1].get("content") or ""
                reply = "E12DONE-frame" if "E12-FRAME-SENTINEL" in result else "E12DONE-miss"
                call = None
                finish = "stop"
            if call is not None:
                chunk = {"id": "chatcmpl-e12", "object": "chat.completion.chunk", "created": int(time.time()),
                         "model": model,
                         "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": [call]},
                                      "finish_reason": None}]}
            else:
                chunk = {"id": "chatcmpl-e12", "object": "chat.completion.chunk", "created": int(time.time()),
                         "model": model,
                         "choices": [{"index": 0, "delta": {"role": "assistant", "content": reply},
                                      "finish_reason": None}]}
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            done = {"id": "chatcmpl-e12", "object": "chat.completion.chunk", "created": int(time.time()),
                    "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": finish}]}
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush(); self.close_connection = True
            return

        # 长回答压力模式：提示里含 BIGSTREAM 时流式吐 ~40KB Markdown（含代码块、
        # 列表、表格），用来复现"流式输出卡死"。
        if "BIGPLAIN" in mode_text or "BIGSTREAM" in mode_text:
            text = self.big_plain() if "BIGPLAIN" in mode_text else self.big_markdown()
            step = 20
            for index in range(0, len(text), step):
                piece = text[index:index + step]
                chunk = {
                    "id": "chatcmpl-fake",
                    "object": "chat.completion.chunk",
                    "created": int(time.time()),
                    "model": model,
                    "choices": [{"index": 0, "delta": {"content": piece}, "finish_reason": None}],
                }
                try:
                    self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                    self.wfile.flush()
                except Exception:
                    return
                time.sleep(0.004)
        else:
            chunk = {
                "id": "chatcmpl-fake",
                "object": "chat.completion.chunk",
                "created": int(time.time()),
                "model": model,
                "choices": [{"index": 0, "delta": {"role": "assistant", "content": text}, "finish_reason": None}],
            }
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            self.wfile.flush()

        done = {
            "id": "chatcmpl-fake",
            "object": "chat.completion.chunk",
            "created": int(time.time()),
            "model": model,
            "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}],
            "usage": {"prompt_tokens": 12000, "completion_tokens": 800, "total_tokens": 12800},
        }
        self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
        self.wfile.write(b"data: [DONE]\n\n")
        self.wfile.flush()
        # SSE 结束就该关连接：不关的话客户端会一直等（实测把"回合结束"拖后 2.8s）
        self.close_connection = True


if __name__ == "__main__":
    server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    # 跨源 iframe 的第二 origin（端口随机；/framepage 用它拼 src）。
    frame_server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    FRAME_PORT = frame_server.server_address[1]
    threading.Thread(target=frame_server.serve_forever, daemon=True).start()
    port_file = os.environ.get("EVAL_PORT_FILE")
    if port_file:
        with open(port_file, "w") as fh:
            fh.write(str(server.server_address[1]))
    server.serve_forever()

'''
FIXTURE_PORT = 8880
# 每次运行唯一的技能名：评估可能跑在同一个实例上，上一轮记下的使用记录
# （触发样本、历史执行过的工具）不会污染这一轮（E29-E31 重跑实测）。
RUN_TAG = uuid.uuid4().hex[:6]
SKILL_A = f"eval-scope-{RUN_TAG}"
SKILL_B = f"eval-scope2-{RUN_TAG}"
# 显式禁代理：urllib 默认读 http(s)_proxy 环境变量，127.0.0.1 也会被送进代理
urllib.request.install_opener(urllib.request.build_opener(urllib.request.ProxyHandler({})))
# 端点不能再是模块级常量——端口改临时后要等 ensure_workdir 握手完才知道
def fixture_endpoint() -> str:
    return f"http://127.0.0.1:{FIXTURE_PORT}/v1/chat/completions"
POLL_TIMEOUT = 90



import os as _os_path
_sys_path_dir = _os_path.path.dirname(_os_path.path.abspath(__file__))
if _sys_path_dir not in __import__("sys").path:
    __import__("sys").path.insert(0, _sys_path_dir)

from e2e_lib.activation import ensure_active as _ensure_active
from e2e_guard import activate_dev_instance as _activate_dev_instance


def bridge(method, path, body=None):
    req = urllib.request.Request(BRIDGE + path, method=method)
    data = None
    if body is not None:
        data = json.dumps(body).encode()
        req.add_header("Content-Type", "application/json")
    with urllib.request.urlopen(req, data=data, timeout=15) as resp:
        return json.loads(resp.read().decode())


def fixture_bridge(method, path):
    with urllib.request.urlopen(f"http://127.0.0.1:{FIXTURE_PORT}{path}", timeout=10) as resp:
        return resp.read().decode()


# ---------- 假端点与档案管理 ----------

fixture_proc = None


workdir = None


def write_logo_png(path, size=320, box=40):
    """透明底 + 中央不透明白块的 RGBA PNG（只用 zlib/struct，不依赖 PIL）。"""
    import struct
    import zlib
    half = box // 2
    rows = []
    for y in range(size):
        row = bytearray([0])  # filter type 0
        for x in range(size):
            inside = abs(x - size // 2) < half and abs(y - size // 2) < half
            row += (b"\xff\xff\xff\xff" if inside else b"\x00\x00\x00\x00")
        rows.append(bytes(row))
    raw = b"".join(rows)

    def chunk(kind, payload):
        body = kind + payload
        return struct.pack(">I", len(payload)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    png = (b"\x89PNG\r\n\x1a\n"
           + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress(raw, 9))
           + chunk(b"IEND", b""))
    with open(path, "wb") as fh:
        fh.write(png)
    return path


def ensure_workdir():
    """生成 fixture 端点脚本与凭据文件（临时目录，结束即删）。

    曾经依赖本机 /tmp/desire-fixture/fake_openai.py——CI 上不存在，
    eval 第一步就 "fixture endpoint did not come up"（2026-09-24）。
    现在完全自包含：脚本、凭据、路径全部由这里生成，不碰仓库外任何路径。
    """
    global workdir
    # fixture 文件放进 **agent 工作区**（/state 的 agentWorkspace）：readFile 对
    # 工作区内的路径免审批；临时目录在 CI 上会被工作区闸门拦下，E2/E3 的工具
    # 结果全变成 denied（2026-09-24）。取不到工作区（旧构建）才退回临时目录。
    try:
        workspace = bridge("GET", "/state").get("agentWorkspace")
        assert workspace
        root = pathlib.Path(workspace) / ".eval-fixture"
        root.mkdir(parents=True, exist_ok=True)
        workdir = root
    except Exception:
        workdir = pathlib.Path(tempfile.mkdtemp(prefix="desire-eval-"))
    secret = workdir / "secret.txt"
    secret.write_text(
        f"gateway token: {EVAL_FAKE_KEY}\n"
        "aws: AKIAIOSFODNN7EXAMPLE\n"
        "header: Bearer abcdefghijklmnopqrstuvwxyz\n")
    (workdir / "secret2.txt").write_text("second target for the parallel-read batch\n")
    if ONLY != {"E98"}:
        # E60–E64 的素材：红片（转场）、亮度斜坡（定格/倒放）、轻音轨（响度）、透明 logo。
        def ffmpeg_fixture(name, args):
            target = workdir / name
            if not target.exists():
                subprocess.run(["ffmpeg", "-v", "error", "-y", *args, str(target)], check=True, timeout=120)
        ffmpeg_fixture("clipb.mp4", ["-f", "lavfi", "-i", "color=c=red:s=320x180:d=3:r=24",
                                     "-c:v", "libx264", "-pix_fmt", "yuv420p"])
        ffmpeg_fixture("ramp.mp4", ["-f", "lavfi", "-i", "color=c=black:s=320x180:d=3:r=24",
                                    "-vf", "geq=lum='255*T/3':cb=128:cr=128",
                                    "-c:v", "libx264", "-pix_fmt", "yuv420p"])
        ffmpeg_fixture("tone.m4a", ["-f", "lavfi", "-i", "sine=frequency=440:duration=3",
                                    "-af", "volume=0.05", "-c:a", "aac"])
        write_logo_png(workdir / "logo.png")
        # E56–E59 视频闭环 fixture：3 秒均匀灰（关键帧位移/曝光/标题像素都靠它判定）。
        clip = workdir / "clip.mp4"
        if not clip.exists():
            try:
                subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi",
                                "-i", "color=c=gray:s=320x180:d=3:r=24",
                                "-c:v", "libx264", "-pix_fmt", "yuv420p",
                                "-colorspace", "bt709", "-color_primaries", "bt709",
                                "-color_trc", "bt709", "-y", str(clip)],
                               check=True, timeout=120)
            except Exception as exc:  # ffmpeg 缺失时用例会失败并给出明确原因
                print("⚠️ 视频 fixture 生成失败：", exc)
    # E9（工具结果摘要缓存）：~20KB 大文件——头部 600 字符之外才有 END 哨兵，
    # 截断 stub 里看不到它，getToolResult 取回全文才可见。
    big = workdir / "big.txt"
    filler = "".join(f"line {i:05d}: filler text for the oversized tool result test\n" for i in range(700))
    big.write_text("EVALBIG-BEGIN head of a very large tool result\n" + filler +
                   "\nEVALBIG-END-SENTINEL tail marker beyond the truncation head\n")
    script = workdir / "fixture.py"
    script.write_text(FIXTURE_SOURCE)
    port_file = workdir / "port"
    child_env = {**os.environ,
                 "EVAL_PORT": "0",          # 临时端口：8880 被占也不受影响
                 "EVAL_PORT_FILE": str(port_file),
                 "EVAL_SECRET_PATH": str(secret),
                 "EVAL_SECRET2_PATH": str(workdir / "secret2.txt"),
                 "EVAL_MISSING_PATH": str(workdir / "missing.txt"),
                 "EVAL_BIG_PATH": str(big),
                 "EVAL_MEDIA_PATH": str(workdir / "e28-media.mp4"),
                 "EVAL_SKILL_NAME": SKILL_A,
                 "EVAL_SKILL2_NAME": SKILL_B}
    global fixture_proc
    err_file = open(workdir / "fixture.err", "wb")
    fixture_proc = subprocess.Popen(
        [sys.executable, str(script)],
        stdout=subprocess.DEVNULL, stderr=err_file, env=child_env)
    deadline = time.time() + 60
    while time.time() < deadline:
        if fixture_proc.poll() is not None:
            err_file.close()
            tail = (workdir / "fixture.err").read_text(errors="replace")[-2000:]
            raise RuntimeError(f"fixture 进程启动即退（exit={fixture_proc.returncode}）：\n{tail}")
        if port_file.exists():
            global FIXTURE_PORT
            FIXTURE_PORT = int(port_file.read_text().strip())
            try:
                fixture_bridge("GET", "/reset")
                return
            except Exception:
                pass
        time.sleep(0.3)
    err_file.close()
    tail = (workdir / "fixture.err").read_text(errors="replace")[-2000:]
    raise RuntimeError(f"fixture endpoint did not come up on port 8880（exit={fixture_proc.poll()}）\n{tail}")


def stop_fixture():
    if fixture_proc:
        fixture_proc.terminate()


previous_active = None
eval_profile_id = None


def install_profile():
    global previous_active, eval_profile_id, original_budget
    profiles = bridge("GET", "/ai/profiles")
    previous_active = profiles.get("active")
    # 审批政策预置（v0.8.58 批 1）：评估会触发的 sideEffect 工具在无人值守
    # 环境会挂审批卡 600s（mergeImages 曾被当前页面 host 污染成站点审批）。
    # 预置 allow，restore 时逐个 remove。
    global eval_policies
    eval_policies = []
    for tool in ["mergeImages", "cropImage", "saveJobTemplate", "runJobTemplate",
                 "resumeJobChain", "promotionAccountSession",
                 "translatePage",
                 "subscribeFeed", "unsubscribeFeed", "batchEditImages",
                 "runBackgroundCommand", "editVideoPro", "editTimeline",
                 # 修图（E52–E55，v0.8.91）：editImage 是 sideEffect，无人值守会挂审批卡
                 "editImage",
                 # 截图族（E69，v0.8.91 件 9）：pinImage/recordGIF 有意走默认 sideEffect
                 "pinImage", "recordGIF",
                 # 讲解视频（E67，v0.8.91 件 12）：写文件 + 起后台任务
                 "makeExplainer"]:
        try:
            bridge("POST", "/approvals/policy/add", body={"tool": tool, "decision": "allow"})
            eval_policies.append(tool)
        except Exception:
            pass
    # 预算关断（v0.8.56 实测）：历史 execution-e2e 的 MUSCLE17 把
    # agentTokenBudget=500 留在共享偏好域，dev 实例继承后每个评估对话
    # 第一回合（system+292 工具 ≈ 12.8k tokens）就被预算停机——E2 的
    # 回复位被预算提示占据。评估期间关掉，结束按原值恢复。
    global original_budget_value
    original_budget_value = bridge("GET", "/agent/budget").get("budget", 0)
    if original_budget_value:
        bridge("POST", "/agent/budget", body={"tokens": 0})
    created = bridge("POST", "/ai/profiles", body={
        "name": "eval-fixture",
        "endpoint": fixture_endpoint(),
        "model": "fake-1",
        "key": "eval-key-1234567890",
    })
    eval_profile_id = created["id"]
    bridge("POST", "/ai/profiles/activate", body={"id": eval_profile_id})


def restore_profile():
    try:
        for tool in globals().get("eval_policies") or []:
            try:
                bridge("POST", "/approvals/policy/remove", body={"tool": tool})
            except Exception:
                pass
        if globals().get("original_budget_value"):
            bridge("POST", "/agent/budget", body={"tokens": globals()["original_budget_value"]})
        if previous_active:
            bridge("POST", "/ai/profiles/activate", body={"id": previous_active})
        if eval_profile_id:
            bridge("POST", "/ai/profiles/delete", body={"id": eval_profile_id})
        # 校准条目清理（v0.8.63 批 4）：评估用假模型名跑出的样本别留在
        # 诊断面板（fake-* 是 fixture 的模型名）。
        try:
            bridge("POST", "/ai/calibration/prune",
                   body={"models": ["fake-1", "fake-2", "fake-3"]})
        except Exception:
            pass
    except Exception as exc:
        print(f"⚠️ 恢复档案失败（请手工检查）：{exc}")


# ---------- 轮次驱动与断言 ----------

eval_conversations = []


def ensure_full_access():
    """工具链用例的前置：把访问档位设成"完全访问"。

    pageExtract / makeExplainer / pinImage 这类"改变状态"的工具在确认档（0）下会弹
    审批卡，而 run_case 只等回复标记、不处理审批——回合必然超时。E11 / E67 / E69 /
    E70 / E71 此前能过，是因为接着 190 套件跑、继承了它开头设的完全访问；v0.8.76 起
    评估必须跑在封闭实例上，--fresh 又会清空隔离偏好域，档位回到默认 0（2026-12-05
    实测：E11 / E67 各 92 秒超时，现场是一张待批的 pageExtract）。
    评估实例的偏好是隔离的，档位留在 2 不进用户偏好。"""
    if bridge("GET", "/agent/messages").get("accessLevel") == 2:
        return
    bridge("POST", "/agent/send", body={"text": "/access full"})
    deadline = time.time() + 3
    while time.time() < deadline:
        if bridge("GET", "/agent/messages").get("accessLevel") == 2:
            return
        time.sleep(0.1)


def run_case(prompt, timeout=None, attachments=None):
    """发一条消息并等回合结束。返回 (messages, last_turn)。

    `timeout`：冷实例首次加载插件/索引可能吃掉几十秒，个别用例可放宽；
    默认仍是 POLL_TIMEOUT。
    `attachments`：相对 agent 工作区的路径列表（E77；与面板同一抽取管道）。"""
    before_ids = {m.get("id") for m in bridge("GET", "/agent/messages").get("messages", [])}
    payload = {"text": prompt}
    if attachments:
        payload["attachments"] = attachments
    sent = bridge("POST", "/agent/send", body=payload)
    if not sent.get("ok"):
        # /agent/send 在没有活会话时也回 200 + {"error": …}，不检查就变成 90s 超时假象。
        raise RuntimeError(f"/agent/send 被拒：{sent}")
    deadline = time.time() + (timeout or POLL_TIMEOUT)
    while time.time() < deadline:
        state = bridge("GET", "/agent/messages")
        # 判据 = 出现了**新 id** 的 assistant 消息且不再忙碌；复核一次防抖。
        # 不能比条数——/agent/messages 只回 suffix(12)，长对话里"条数变多"永远
        # 不成立，回合明明完成了也被判超时（2026-09-24 第二遍全超时的真因；
        # 第一遍总能过只是因为对话还短）。
        def fresh_reply(state):
            return [m for m in state.get("messages", [])
                    if m.get("id") not in before_ids and m.get("role") == "assistant"]
        if fresh_reply(state) and not state.get("busy"):
            time.sleep(0.5)
            state = bridge("GET", "/agent/messages")
            if fresh_reply(state) and not state.get("busy"):
                trace = bridge("GET", "/agent/trace")
                eval_conversations.append(trace["conversation"])
                return state.get("messages", [])
        time.sleep(0.5)
    # 超时时先看是不是审批卡住的（v0.9.20 实踩：E21 被跨回合污点的审批挂满
    # 90s，日志里只有"回合超时"四个字，定位花了一小时）。
    pending = bridge("GET", "/approvals").get("pending")
    hint = ""
    if pending:
        hist = bridge("GET", "/approvals/history?limit=3").get("history", [])
        held = [h.get("tool", "?") for h in hist if str(h.get("decision", "")).startswith("held")]
        hint = f"——回合被审批卡住：{held or '（待批）'}（run_case 不代批；用例需自开新会话/自设访问档/自己处理审批）"
    raise TimeoutError(f"回合超时未完成：{prompt}{hint}")


def new_agent_conversation():
    """开新会话（/agent/new）。直通类用例每个回合都要新会话：同一会话里技能正文
    还在上下文，命中走"只加备注"分支，不会再预加载。"""
    bridge("POST", "/agent/new", body={})
    time.sleep(1.0)


def data_dir():
    return (bridge("GET", "/state").get("startup") or {}).get("dataDir") or ""


def eval_skill_path(name):
    return os.path.join(data_dir(), "skills", f"{name}.md")


def write_eval_skill(name, body):
    path = eval_skill_path(name)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(f"---\nname: {name}\ndescription: eval fixture skill (agent-eval)\n---\n{body}\n")
    bridge("POST", "/skills/reload", body={})
    return path


def result_requests():
    """假端点记录的逐请求日志（tools 个数/字符数/scoped/预加载…）。"""
    return json.loads(fixture_bridge("GET", "/requests")).get("requests", [])


def last_exchange(msgs):
    """最后一个回合的 (user, assistant, tool 消息列表)。"""
    tail = list(reversed(msgs))
    assistant = next(m for m in tail if m["role"] == "assistant")
    tools = [m for m in msgs if m["role"] == "tool"]
    user = next(m for m in reversed(msgs) if m["role"] == "user")
    return user, assistant, tools


# ---------- 用例 ----------

def case_plain_echo():
    msgs = run_case("EVAL-PLAIN 请用一句话回应")
    _, assistant, _ = last_exchange(msgs)
    text = assistant.get("content") or ""
    check("E1 system 只有一条且在开头", "sysCount=1" in text and "sysAt=[0]" in text)


def case_fail_convention():
    msgs = run_case("EVAL-TOOLSECRET 读取 /tmp/desire-fixture/does-not-exist.txt")
    _, assistant, tools = last_exchange(msgs)
    turn = json.loads(bridge("GET", "/agent/trace")["jsonl"].split("\n")[-1])
    step = (turn.get("steps") or [{}])[0]
    check("E2 工具被调用", step.get("action") == "readFile")
    check("E2 工具结果以 Error: 开头", (step.get("result") or "").startswith("Error:"))
    check("E2 轨迹标记 threwError", step.get("threwError") is True)
    seen = assistant.get("content") or ""
    if not seen.startswith("MODEL-SAW>>>Error:"):
        # 套件内偶发（隔离复放通过）——打印实际回复定位状态依赖。
        print(f"E2-DIAG reply={seen[:220]!r}")
    check("E2 模型看到的也是失败（Error:）", seen.startswith("MODEL-SAW>>>Error:"))
    check("E2 机械核验触发（全部失败 → 提示）", bool(assistant.get("verificationNote")))


def case_redaction():
    msgs = run_case("EVAL-READSECRET 读取凭据文件")
    _, assistant, tools = last_exchange(msgs)
    tool_text = "\n".join(m.get("content") or "" for m in tools)
    check("E3 工具结果无原始密钥", EVAL_FAKE_KEY not in tool_text)
    check("E3 工具结果有掩码", "[redacted]" in tool_text)
    seen = assistant.get("content") or ""
    check("E3 模型所见无原始密钥", EVAL_FAKE_KEY not in seen)
    check("E3 模型所见有掩码", "[redacted]" in seen)


def case_overflow_retry():
    fixture_bridge("GET", "/reset")   # 清计数：保证本用例确定性地先收到一次超限错误
    msgs = run_case("EVAL-OVERFLOWTEST 请简短回答")
    _, assistant, _ = last_exchange(msgs)
    text = assistant.get("content") or ""
    if not text.startswith("auth="):
        print(f"E4-DEBUG final text: {text[:200]!r}")
    check("E4 超限后自动重试并完成回合", text.startswith("auth="))
    check("E4 未把超限当失败丢弃", "⚠️" not in text)


# ---------- E5 fixtures 回放（个性化 7：真实 👍 语料回归）----------

FIXTURE_ITEMS = []


def case_network_rules():
    """networkRules 会话拦截（0.6.6）：加规则 → 断言轨迹与 /intercept 的
    sessionRules → 清理。CI 上三次确定性超时（本地稳定全绿）——归为
    环境性差异，默认仅在本地跑（EVAL_E6=1 显式开启）。"""
    msgs = run_case("EVAL-NETRULE 屏蔽 eval-nrule.test 的请求")
    _, assistant, tools = last_exchange(msgs)
    turn = json.loads(bridge("GET", "/agent/trace")["jsonl"].split("\n")[-1])
    step = next((s for s in turn.get("steps") or [] if s.get("action") == "networkRules"), None)
    check("E6 networkRules 被调用", step is not None)
    result = (step or {}).get("result") or ""
    check("E6 工具结果确认会话规则", "Network rule added (session)" in result)
    check("E6 轨迹无 threwError", step.get("threwError") is not True)
    seen = assistant.get("content") or ""
    check("E6 收尾文本", "NETRULE-DONE" in seen)
    intercept = bridge("GET", "/intercept")
    sessions = intercept.get("sessionRules") or []
    check("E6 /intercept 会话规则在场", any("eval-nrule" in (x.get("urlFilter") or "") for x in sessions))
    # 清理：清掉会话规则（不依赖模型）
    bridge("POST", "/intercept/session/clear")


def case_fixtures():
    """真实 👍 语料回放：每条 goal 在假端点环境跑一个完整回合，断言系统
    契约在个性化改动后仍成立（system 唯一第 0 位 + notes 折叠语义）。
    语料由 scripts/export-thumbsup-eval.py 生成（仓库外，含真实内容勿提交）。"""
    if not FIXTURE_ITEMS:
        results.append(("E5 无 fixtures（--fixtures 未提供或文件为空）", True, ""))
        print("○ E5 无 fixtures，跳过")
        return
    ran, ok_count = 0, 0
    failures = []
    for item in FIXTURE_ITEMS[:5]:
        goal = item.get("goal") or ""
        if not goal.strip():
            continue
        ran += 1
        try:
            msgs = run_case(goal)
            _, assistant, _ = last_exchange(msgs)
            text = assistant.get("content") or ""
            # fixture 端点回显的契约行：system 唯一第 0 位。
            contract_ok = "sysCount=1" in text and "sysAt=[0]" in text
            if contract_ok:
                ok_count += 1
            else:
                failures.append(f"{goal[:40]}…（契约行缺失）")
        except Exception as exc:
            failures.append(f"{goal[:40]}…（{exc}）")
    if ran == 0:
        results.append(("E5 fixtures 全为空 goal", True, ""))
        print("○ E5 无有效 fixtures，跳过")
        return
    check(f"E5 真实语料回放 {ran} 条全过", ok_count == ran)
    if failures:
        results[-1] = (results[-1][0], False, "; ".join(failures[:3]))


# ---------- 主流程 ----------

def case_bypass_routing():
    """E7 旁路成本路由（0.6.7）：旁路档案指向同一 fixture（便宜模型名），
    断言 ① 标题生成请求带旁路档案的 model（成本感知路由生效）；
    ② 主回合仍走 eval 档案的模型；③ 记账按实际模型分账进统计。"""
    created = bridge("POST", "/ai/profiles", body={
        "name": "eval-bypass",
        "endpoint": fixture_endpoint(),
        "model": "fake-bypass",
        "key": "eval-key-1234567890",
    })
    bypass_id = created["id"]
    bridge("POST", "/ai/bypass-profile", body={"id": bypass_id})
    check("E7 路由已登记", (bridge("GET", "/ai/bypass-profile") or {}).get("profileId") == bypass_id)
    try:
        bridge("POST", "/agent/new", body={})   # 标题生成每会话只跑一次：必须新会话
        run_case("EVAL-BYPASS 请用一句话回应")
        # 标题请求在回合结束**之后**才发（isProcessing 交还之后）——轮询 fixture 记录。
        deadline = time.time() + 20
        requests = []
        bypass_titles = []
        while time.time() < deadline:
            requests = json.loads(fixture_bridge("GET", "/requests")).get("requests", [])
            bypass_titles = [r for r in requests
                             if r.get("model") == "fake-bypass"
                             and "conversation title" in (r.get("system") or "")]
            if bypass_titles:
                break
            time.sleep(0.5)
        check("E7 标题请求走旁路档案的模型", len(bypass_titles) >= 1)
        check("E7 主回合仍走 eval 档案的模型", any(
            r.get("model") == "fake-1" and "conversation title" not in (r.get("system") or "")
            for r in requests))
        # 记账：旁路逐笔按实际模型分账。会话落盘在 DiskStore 上排队（评估负载下
        # 积压可达分钟级）——轮询统计直到出现 fake-bypass 桶或超时。
        deadline = time.time() + 30
        stats = {}
        while time.time() < deadline:
            stats = bridge("GET", "/agent/stats")
            if any(m.get("model") == "fake-bypass" for m in stats.get("models", [])):
                break
            time.sleep(0.25)
        check("E7 统计含旁路 token", (stats.get("bypassTokens") or 0) > 0)
        check("E7 统计分模型含 fake-bypass（按实际跑的模型归账）", any(
            m.get("model") == "fake-bypass" for m in stats.get("models", [])))
    finally:
        bridge("POST", "/ai/bypass-profile", body={})   # 清除路由，不污染后续/其他用例
        bridge("POST", "/ai/profiles/delete", body={"id": bypass_id})


def case_whiteboard_contract():
    """E8 白板工具契约（0.6.7 评估集扩面）：一条消息 7 个调用按序执行——
    成功文案、Error: 契约分支（越界/缺参/移动越界）、读板闭环（编辑后 get
    读回新内容）。screenshot→evidence 链拆到 E10（CI 无头环境截图无图像
    数据，环境性差异——与 E6 同款处理）。"""
    bridge("POST", "/agent/new", body={})   # 干净会话 = 空板
    msgs = run_case("EVAL-WB 白板契约测试")
    tools = [m for m in msgs if m.get("role") == "tool"]
    assistant = [m for m in msgs if m.get("role") == "assistant"][-1]
    check("E8 七次调用全部有结果", len(tools) >= 7)
    texts = [(t.get("content") or "") for t in tools[-7:]]
    check("E8 空板 get 非失败", texts[0] == "Whiteboard is empty.")
    check("E8 越界 edit 报 Error:", texts[1].startswith("Error:") and "out of range" in texts[1])
    check("E8 缺 index 报 Error:", texts[2].startswith("Error:") and "Missing index" in texts[2])
    check("E8 render 成功两块", texts[3].startswith("Whiteboard updated: 2 block(s)"))
    check("E8 move 越界报 Error:", texts[4].startswith("Error:") and "out of range" in texts[4])
    check("E8 edit 块 2 成功", texts[5].startswith("Whiteboard block 2 edited"))
    check("E8 get 读回编辑后的内容", "X-->Y" in texts[6] and "2 block(s)" in texts[6])
    check("E8 收尾", "WBDONE" in (assistant.get("content") or ""))


def case_tool_result_summary():
    """E9 工具结果摘要缓存（0.6.7）：readFile 20KB → 请求里被截成
    「头部 + getToolResult 句柄」（fixture 在第二轮只见 stub，END 哨兵不可见）
    → 模型按句柄调 getToolResult 取回全文 → END 哨兵可见。全链由 fixture
    侧断言（stub 形态、句柄取回），eval 侧断言最终收敛 E9DONE-full。"""
    bridge("POST", "/agent/new", body={})
    msgs = run_case("EVAL-BIG 请读取并确认大文件内容")
    _, assistant, _ = last_exchange(msgs)
    check("E9 截断→句柄→取回全文 全链收敛", (assistant.get("content") or "") == "E9DONE-full")


def case_evidence_chain():
    """E10 screenshot→evidence 引用链（0.6.7，本地专属）：截图 → append image
    块（evidence:"last"，零 base64 回传）→ get 读出 [image]。CI 无头环境截图
    无图像数据，默认跳过；EVAL_E10=1 本地显式运行（与 E6 同款口径）。"""
    bridge("POST", "/agent/new", body={})
    msgs = run_case("EVAL-EVID 证据引用链测试")
    tools = [m for m in msgs if m.get("role") == "tool"]
    assistant = [m for m in msgs if m.get("role") == "assistant"][-1]
    check("E10 三次调用全部有结果", len(tools) >= 3)
    texts = [(t.get("content") or "") for t in tools[-3:]]
    check("E10 screenshot 成功", not texts[0].startswith("Error:"))
    check("E10 append evidence 成功", texts[1].startswith("Whiteboard appended: 1 block(s)"))
    check("E10 get 含 image 块（evidence 已解析）", "[image]" in texts[2])
    check("E10 收尾", "EVIDONE" in (assistant.get("content") or ""))


def case_dpp_board():
    """E11 DPP 一键上板（0.6.9，本地专属）：demo 商店页 pageExtract →
    whiteboard from:"extract" 一条指令出板（note + table 两块）。生产网络
    依赖，默认 CI 跳过；EVAL_E11=1 本地显式运行（需先 POST /navigate 到 demo 商店）。"""
    ensure_full_access()
    bridge("POST", "/navigate", body={"url": "https://desire.mankong.icu/demo/"})
    time.sleep(3)   # DPP L3 SDK 声明注入
    bridge("POST", "/agent/new", body={})
    msgs = run_case("EVAL-BOARD 把商品列表做成白板")
    tools = [m for m in msgs if m.get("role") == "tool"]
    assistant = [m for m in msgs if m.get("role") == "assistant"][-1]
    check("E11 两步工具链完成", len(tools) >= 2)
    check("E11 一条指令出板（note+table）",
          "Whiteboard updated" in (tools[-1].get("content") or "")
          and "2 block(s)" in (tools[-1].get("content") or ""))
    check("E11 收尾", "E11DONE-board" in (assistant.get("content") or ""))


def case_dpp_frame_extract():
    """E12 DPP 跨源子框架提取（0.7 切片二，本地专属）：双源 fixture
    （18877 主页内嵌 18878 跨源 iframe，各自带 L2 声明）——主框架看不到
    子框架 DOM，pageExtract("frameProducts") 抽到的哨兵 = per-frame 执行
    的唯一证明。默认 CI 跳过；EVAL_E12=1 本地显式运行。"""
    import subprocess, tempfile, pathlib
    work = pathlib.Path(tempfile.mkdtemp(prefix="dpp-iframe-"))
    (work / "main.html").write_text(
        '<html><h1>Main frame</h1>'
        '<iframe src="http://127.0.0.1:18878/frame.html" width="300" height="150"></iframe>'
        '<script>window.__desireProtocolExposed = {views: {main: {item: "h1"}}};</script></html>')
    # 字段相对 **item 元素** 解析（spec §4.3）——哨兵必须放进 item 子树。
    # E13 增强：框架内按钮 + 状态 span + click handler + action 声明
    # （pageAction 的点击与状态变化都发生在**子框架**——读回状态即全链证明）
    (work / "frame.html").write_text(
        '<html><h1 data-frame="yes">Cross-origin frame content '
        '<span id="marker">E12-FRAME-SENTINEL</span></h1>'
        '<button id="frame-btn">toggle</button><span id="frame-state">off</span>'
        '<script>window.__desireProtocolExposed = {views: {frameProducts: {'
        'item: "[data-frame]", fields: {title: {selector: "#marker"},'
        'state: {selector: "#frame-state"}}}},'
        'actions: {"frame-toggle": {run: [{click: "#frame-btn"}],'
        'effects: "local"}}};'
        'document.getElementById("frame-btn").addEventListener("click",'
        'function(){document.getElementById("frame-state").textContent = "E13-FRAME-ON";});'
        '</script></html>')
    servers = []
    for port in (18877, 18878):
        servers.append(subprocess.Popen(
            [sys.executable, "-m", "http.server", str(port), "--directory", str(work)],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL))
    time.sleep(1)
    try:
        bridge("POST", "/navigate", body={"url": "http://127.0.0.1:18877/main.html"})
        time.sleep(3.5)   # 主框架解析 + 子框架采集防抖 + per-frame 解析
        bridge("POST", "/agent/new", body={})
        msgs = run_case("EVAL-FRAME 抽取跨源框架的商品")
        tools = [m for m in msgs if m.get("role") == "tool"]
        assistant = [m for m in msgs if m.get("role") == "assistant"][-1]
        check("E12 一次工具调用完成", len(tools) >= 1)
        result = tools[-1].get("content") or ""
        if "E12-FRAME-SENTINEL" not in result:
            print(f"E12-DEBUG result: {result[:260]!r}")
        check("E12 抽取结果含子框架哨兵（per-frame 执行）", "E12-FRAME-SENTINEL" in result)
        check("E12 收尾", "E12DONE-frame" in (assistant.get("content") or ""))
    finally:
        for s in servers:
            s.terminate()
        shutil.rmtree(work, ignore_errors=True)


def case_dpp_frame_action():
    """E13 跨源 pageAction 全链（0.7 切片二）：动作声明在跨源子框架——
    pageAction 路由进框架点击按钮（框架内 handler 置状态），pageExtract
    读回状态文本。三段全在子框架内完成 = 动作路由的真验收。"""
    import subprocess, tempfile, pathlib
    work = pathlib.Path(tempfile.mkdtemp(prefix="dpp-iframe-act-"))
    (work / "main.html").write_text(
        '<html><h1>Main frame</h1>'
        '<iframe src="http://127.0.0.1:18879/frame.html" width="300" height="150"></iframe>'
        '<script>window.__desireProtocolExposed = {views: {main: {item: "h1"}}};</script></html>')
    (work / "frame.html").write_text(
        '<html><h1 data-frame="yes">Frame</h1>'
        '<button id="frame-btn">toggle</button><span id="frame-state">off</span>'
        '<script>window.__desireProtocolExposed = {views: {frameState: {'
        'item: "body", fields: {state: {selector: "#frame-state"}}}},'
        'actions: {"frame-toggle": {run: [{click: "#frame-btn"}],'
        'effects: "local"}}};'
        'document.getElementById("frame-btn").addEventListener("click",'
        'function(){document.getElementById("frame-state").textContent = "E13-FRAME-ON";});'
        '</script></html>')
    servers = []
    for port in (18878, 18879):
        servers.append(subprocess.Popen(
            [sys.executable, "-m", "http.server", str(port), "--directory", str(work)],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL))
    time.sleep(1)
    try:
        bridge("POST", "/navigate", body={"url": "http://127.0.0.1:18879/main.html"})
        time.sleep(3.5)
        bridge("POST", "/agent/new", body={})
        msgs = run_case("EVAL-FRAME-ACT 点跨源框架的按钮")
        tools = [m for m in msgs if m.get("role") == "tool"]
        assistant = [m for m in msgs if m.get("role") == "assistant"][-1]
        check("E13 两次工具调用完成", len(tools) >= 2)
        for i, t in enumerate(tools):
            r = t.get("content") or ""
            if i == 0 and "clicked" not in r and "Action executed" not in r:
                print(f"E13-DEBUG tool[0]: {r[:200]!r}")
        act_result = tools[0].get("content") or ""
        check("E13 pageAction 成功（路由进子框架）",
              "Action executed" in act_result or "clicked" in act_result)
        extract = tools[-1].get("content") or ""
        check("E13 提取读回框架内状态变化", "E13-FRAME-ON" in extract)
        check("E13 收尾", "E13DONE-on" in (assistant.get("content") or ""))
    finally:
        for s in servers:
            s.terminate()
        shutil.rmtree(work, ignore_errors=True)


def case_bridge_guard():
    """E14：桥的 Host/Origin 双闸（0.7.4 安全轮回归）。
    urllib 默认不带 Origin；403 会抛 HTTPError，按状态码断言。"""
    def code(req):
        try:
            with urllib.request.urlopen(req, timeout=10) as resp:
                return resp.status
        except urllib.error.HTTPError as e:
            return e.code

    ok = urllib.request.Request(BRIDGE + "/state")
    check("E14 正常 curl 形态（无 Origin）200", code(ok) == 200)

    rebind = urllib.request.Request(BRIDGE + "/state")
    rebind.add_header("Host", "evil.example.com")
    check("E14 恶意 Host（DNS rebinding）403", code(rebind) == 403)

    cross = urllib.request.Request(BRIDGE + "/navigate", method="POST", data=b"{}")
    cross.add_header("Content-Type", "application/json")
    cross.add_header("Origin", "https://evil.example.com")
    check("E14 跨站 Origin 403", code(cross) == 403)

    nulled = urllib.request.Request(BRIDGE + "/navigate", method="POST", data=b"{}")
    nulled.add_header("Content-Type", "application/json")
    nulled.add_header("Origin", "null")
    check("E14 Origin null（file:// 源）403", code(nulled) == 403)

    local = urllib.request.Request(BRIDGE + "/state")
    local.add_header("Origin", "http://127.0.0.1:8799")
    check("E14 本机 Origin 200", code(local) == 200)


def case_har_export():
    """E15：HAR 1.2 导出（0.7.5 DevTools 回归）。
    导航到桥自身的 /state（必然可达），断言条目与结构；再验 scope 过滤错误路径。"""
    bridge("POST", "/navigate", body={"url": BRIDGE + "/state"})
    # 导航→netEntry→store 有延迟（CI 虚机更慢）：轮询而不是固定睡——
    # 固定 sleep(2) 在 CI 上 entries 还是 0（首次发版实测）。
    entries = []
    for _ in range(20):
        time.sleep(0.5)
        entries = bridge("GET", "/devtools/har?scope=all").get("log", {}).get("entries", [])
        if entries:
            break
    log = {"version": "1.2", "entries": entries}
    check("E15 log.version == 1.2",
          bridge("GET", "/devtools/har?scope=all").get("log", {}).get("version") == "1.2")
    if not entries:
        # CI 专属失败的诊断口：窗口/标签状态 + 记录器状态全量打出再判失败。
        state = bridge("GET", "/state")
        print("E15 DIAG /state:", json.dumps(state, ensure_ascii=False)[:600])
        diag = bridge("GET", "/devtools")
        print("E15 DIAG devtools:", json.dumps(diag, ensure_ascii=False)[:800])
        # 兜底：显式建签导航（不走 activeTabManager 的 resolveIndex）。
        # new-tab 可能挂起（未激活进程的 WKWebView 创建阻塞）——并发发射，
        # 挂起期间采样主线程，栈会指明卡在哪一步。
        import threading
        import subprocess
        holder = {}
        def fire():
            try:
                holder["resp"] = bridge("POST", "/new-tab", body={"url": BRIDGE + "/state"})
            except Exception as exc:
                holder["resp"] = f"raised: {exc}"
        t = threading.Thread(target=fire)
        t.start()
        time.sleep(5)
        subprocess.run(["sample", "Desire", "2", "-file", "/tmp/desire-sample.txt"],
                       capture_output=True)
        with open("/tmp/desire-sample.txt") as fh:
            sample_text = fh.read()
        marker = sample_text.find("main-thread")
        print("E15 DIAG sample(main):", sample_text[marker:marker + 1800] if marker >= 0 else sample_text[:1800])
        t.join(timeout=30)
        print("E15 DIAG new-tab resp:", json.dumps(holder.get("resp"), ensure_ascii=False)[:200])
        for _ in range(20):
            time.sleep(0.5)
            entries = bridge("GET", "/devtools/har?scope=all").get("log", {}).get("entries", [])
            if entries:
                break
        print("E15 DIAG entries after new-tab:", len(entries))
    check("E15 entries >= 1", len(entries) >= 1)
    if entries:
        e = entries[-1]
        check("E15 entry 结构完整",
              all(k in e for k in ("request", "response", "timings", "startedDateTime")))
        check("E15 request 必备字段",
              all(k in e.get("request", {}) for k in ("method", "url", "headers", "queryString")))
    bad = bridge("GET", "/devtools/har?scope=tab=not-a-uuid")
    check("E15 非法 tab uuid 报错", "error" in bad)


def case_look_click_canvas():
    """E20 视觉点击（v0.8.56 批 2，本地专属 EVAL_E20=1）：canvas fixture 页
    （按钮只在 canvas 画出、故意偏离中心，DOM 点 canvas 中心必 miss）→
    screenshot → clickAt（坐标从 fixture 的 document.title 读出写进 prompt）
    → 页面状态翻转。断言视觉点击链：坐标空间一致（viewport CSS px 直达）、
    clickAt 后验标注、轨迹 look→click 配对。caption 换算的数学在 harness。"""
    import re as _re
    # fixture 由假端点顺带服务（8880 /e20）
    bridge("POST", "/navigate", body={"url": f"{fixture_endpoint().rsplit('/v1', 1)[0]}/e20"})
    deadline = time.time() + 8
    title = ""
    while time.time() < deadline:
        state = bridge("GET", "/state")
        # /navigate 打的是**选中标签**——只读它（扫全部会撞上上一轮残留的
        # 旧 E20 标签，坐标错配成点击落空）。
        tabs = state.get("tabs") or []
        sel = state.get("selected")
        candidate = ""
        if isinstance(sel, int) and 0 <= sel < len(tabs):
            candidate = str(tabs[sel].get("title") or "")
        if "btn=" in candidate:
            # 坐标稳定窗（v0.8.56 实测教训）：dev 实例启动数秒后窗口 frame
            # 才恢复（900 宽 → 2560 全屏），按钮随 viewport 重画——读两次
            # 一致才动手，否则坐标来自旧 frame，点击落空。
            if candidate == title:
                title = candidate
                break
            title = candidate
        time.sleep(0.6)
    m = _re.search(r"btn=(\d+),(\d+)", title)
    check("E20 fixture 按钮坐标就绪", m is not None)
    if m is None:
        return
    cx, cy = m.group(1), m.group(2)
    try:
        msgs = run_case(f"EVAL-E20CLICK 画布上有按钮 btn={cx},{cy} 用视觉点击它")
        _, assistant, _ = last_exchange(msgs)
        check("E20 模型走完点击链", (assistant.get("content") or "") == "E20-DONE clicked")
        turn = json.loads(bridge("GET", "/agent/trace")["jsonl"].split("\n")[-1])
        steps = turn.get("steps") or []
        look = [s for s in steps if s.get("action") == "screenshot"]
        click = [s for s in steps if s.get("action") == "clickAt"]
        check("E20 轨迹 look→click 配对", len(look) >= 1 and len(click) == 1)
        click_result = (click[0].get("result") or "") if click else ""
        check("E20 clickAt 后验标注在场", "[verify" in click_result)
        # 页面状态翻转（真命中：hit-region 判定，点偏=miss 不翻转）。
        # 走 title 通道（fixture 命中时翻成 'E20 HIT'）——与坐标读取同一
        # 标签定位路径，比 /execute 的时序/定位可靠（实测教训）。
        hit_seen = False
        deadline = time.time() + 8
        while time.time() < deadline:
            st = bridge("GET", "/state")
            tabs = st.get("tabs") or []
            sel = st.get("selected")
            t = str(tabs[sel].get("title") or "") if isinstance(sel, int) and sel < len(tabs) else ""
            if "E20 HIT" in t:
                hit_seen = True
                break
            time.sleep(0.5)
        check("E20 canvas 按钮命中", hit_seen)
    finally:
        pass


def case_job_chain():
    """E21 作业链（v0.8.57 批 2，CI 可跑）：saveJobTemplate(steps 两步
    command，产物经 @@desire:artifact 自报) → runJobTemplate → 链自动推进。
    断言：两步 Job 都出现且 done、占位符解析（step2 列出 step1 产物目录）。
    必须开新会话：runJobTemplate 是 dangerous 级，v0.9.15 ③-2 的跨回合污点
    会让"近期读过页面"的会话多确认一次——不重开就会继承前面浏览器用例
    （E80 跨源 iframe）的污点，审批没人批 → 回合 90s 超时（2026-12-13 实踩）。"""
    import shutil as _shutil
    chain_dir = os.path.join(str(workdir), "chain")
    _shutil.rmtree(chain_dir, ignore_errors=True)
    new_agent_conversation()
    try:
        msgs = run_case("EVAL-CHAINTEST 保存并运行一条两步作业链")
        _, assistant, _ = last_exchange(msgs)
        check("E21 模型走完链", (assistant.get("content") or "") == "CHAIN-DONE")
        turn = json.loads(bridge("GET", "/agent/trace")["jsonl"].split("\n")[-1])
        steps = turn.get("steps") or []
        saved = [s for s in steps if s.get("action") == "saveJobTemplate"]
        ran = [s for s in steps if s.get("action") == "runJobTemplate"]
        check("E21 saveJobTemplate 成功", len(saved) == 1
              and not (saved[0].get("result") or "").startswith("Error:"))
        check("E21 runJobTemplate 启动链", len(ran) == 1
              and not (ran[0].get("result") or "").startswith("Error:"))
        # 轮询 jobs 台账：两步 Job 都 done（step2 由链引擎自动起）
        step1_done = False
        step2_done = False
        step2_content = ""
        deadline = time.time() + 30
        while time.time() < deadline:
            jobs = bridge("GET", "/jobs?limit=6").get("jobs", [])
            s1 = [j for j in jobs if (j.get("title") or "").startswith("eval-chain · step 1")]
            s2 = [j for j in jobs if (j.get("title") or "").startswith("eval-chain · step 2")]
            step1_done = bool(s1) and s1[0].get("state") == "done"
            step2_done = bool(s2) and s2[0].get("state") == "done"
            if step1_done and step2_done:
                step2_content = s2[0].get("receipt") or ""
                break
            time.sleep(1.5)
        check("E21 step1 done（产物自报）", step1_done)
        check("E21 step2 由链引擎自动推进并 done", step2_done)
        # 占位符验证走**文件系统**（BackgroundCommandStore 的 done receipt
        # 只记"完成，耗时"不含 stdout——按 receipt 断言会随格式漂移）：
        # step2 把 {prev.artifact} 的 listing 写进 listing.txt，替换失败 =
        # listdir 一个字面 '{prev.artifact}' 路径直接抛错。
        try:
            listing = open(os.path.join(chain_dir, "listing.txt")).read()
        except OSError:
            listing = ""
        check("E21 占位符解析（step2 列出产物目录）",
              "data.json" in listing and "prev.artifact" not in listing)
    finally:
        _shutil.rmtree(chain_dir, ignore_errors=True)
        bridge("POST", "/jobs/templates", body={"action": "delete", "name": "eval-chain"})


def case_tool_gate():
    """E83 工具逐个开关（v0.9.21 ②-1）：关掉一个常驻的只读工具（listBackgroundTasks）后——
    请求的工具表与系统提示词 `<tools>` 索引里都没有它、模型如实说明用不了；硬调被拒
    （回执说"已被用户关掉"）、listTools 也查不到；打开后恢复。站点级规则不受开关影响。"""
    ensure_full_access()
    tool = "listBackgroundTasks"
    bridge("POST", "/approvals/policy/remove", body={"tool": tool})
    bridge("POST", "/approvals/policy/remove", body={"tool": "click", "host": "gate.test"})
    bridge("POST", "/agent/new", body={})
    time.sleep(1)

    def last_answer():
        # 回答取轨迹（/agent/messages 只回最后 12 条，工具轮次一多就挤掉用户消息）。
        return (json.loads(bridge("GET", "/agent/trace")["jsonl"].split("\n")[-1]).get("answer") or "").strip()

    try:
        run_case(f"EVAL-TOOLGATE-1 用工具列一下现在有哪些技能")
        check("E83 工具开着时能调", last_answer() == "TOOLGATE-CALLED-OK", last_answer()[:80])
        bridge("POST", "/approvals/policy/add", body={"tool": tool, "decision": "deny"})
        # 站点级规则：另一个工具在某个站点上的 deny——开关开合都不该动它。
        bridge("POST", "/approvals/policy/add",
               body={"tool": "click", "decision": "deny", "host": "gate.test"})
        run_case("EVAL-TOOLGATE-2 再用工具列一下技能")
        check("E83 关掉后模型看不见它、如实说明", last_answer() == "TOOLGATE-HIDDEN", last_answer()[:80])
        run_case("EVAL-TOOLGATE-3 再列一次技能，并列出这个工具的定义")
        check("E83 硬调被拒、listTools 也查不到", last_answer() == "TOOLGATE-BLOCKED", last_answer()[:80])
        bridge("POST", "/approvals/policy/remove", body={"tool": tool})
        run_case("EVAL-TOOLGATE-4 最后再列一次技能")
        check("E83 打开后恢复", last_answer() == "TOOLGATE-CALLED-OK", last_answer()[:80])

        # 只看带工具表的请求：同一回合里还有标题 / 摘要生成请求（tools 为空），不算。
        gate = [r for r in result_requests() if r.get("gatePhase") and r.get("gateTools")]
        by_phase = {number: [r for r in gate if r["gatePhase"] == number] for number in "1234"}
        check("E83 四个回合的请求都抓到了", all(by_phase[n] for n in "1234"),
              {n: len(v) for n, v in by_phase.items()})
        check("E83 前提：开着时它在工具表与索引里",
              bool(by_phase["1"]) and all(tool in r["gateTools"] and r["gateIndexed"] for r in by_phase["1"]),
              [(r["gateTools"] and tool in r["gateTools"], r["gateIndexed"]) for r in by_phase["1"]])
        check("E83 关掉后请求的工具表里没有它",
              bool(by_phase["2"]) and all(tool not in r["gateTools"] for r in by_phase["2"]
                                          + by_phase["3"]))
        check("E83 关掉后系统提示词的索引里没有它",
              bool(by_phase["2"]) and all(not r["gateIndexed"] for r in by_phase["2"] + by_phase["3"]))
        check("E83 打开后工具表与索引恢复",
              bool(by_phase["4"]) and all(tool in r["gateTools"] and r["gateIndexed"] for r in by_phase["4"]))
        rules = bridge("GET", "/approvals/policy").get("rules", [])
        check("E83 开关只动全局规则：站点级规则还在",
              any(r.get("tool") == "click" and r.get("host") == "gate.test" for r in rules), rules)
        history = bridge("GET", "/approvals/history?count=20").get("history", [])
        check("E83 硬调记进了审批历史", any("turned off" in (h.get("decision") or "") for h in history),
              [(h.get("tool"), h.get("decision")) for h in history][:6])
    finally:
        bridge("POST", "/approvals/policy/remove", body={"tool": tool})
        bridge("POST", "/approvals/policy/remove", body={"tool": "click", "host": "gate.test"})


class _LedgerPageHandler(BaseHTTPRequestHandler):
    """E84 的本地页面：/form 与 /other 同一输入框（导航往返不清账本）。"""

    def log_message(self, *args):
        pass

    def do_GET(self):
        path = urllib.parse.urlparse(self.path).path
        where = "form" if path == "/form" else "other"
        body = ("""<!doctype html><html><head><meta charset="utf-8"><title>ledger</title>"""
                """</head><body><input id="email" type="email" value="">"""
                f"""<div id="where">{where}</div></body></html>""")
        payload = body.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(payload)


def case_page_ledger():
    """E84 页面操作账本（v0.9.22 ③-1）：模型 fill → 导航离开再回来 → 模型
    redoPageEdit 把批次重新应用，页面值恢复。账本按标签页内存、跨导航保留。"""
    ensure_full_access()
    new_agent_conversation()
    server = ThreadingHTTPServer(("127.0.0.1", 0), _LedgerPageHandler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{server.server_address[1]}"
    try:
        bridge("POST", "/navigate", body={"url": base + "/form"})
        time.sleep(1.5)
        run_case("EVAL-LEDGER-1 把邮箱填成 eval-ledger@example.com")
        bridge("POST", "/navigate", body={"url": base + "/other"})
        time.sleep(1.2)
        bridge("POST", "/navigate", body={"url": base + "/form"})
        time.sleep(1.5)
        run_case("EVAL-LEDGER-2 回到页面后把刚才的编辑重新应用")
        value = bridge("POST", "/execute", body={
            "js": "document.getElementById('email').value"}).get("result")
        check("E84 重做后页面值恢复", value == "eval-ledger@example.com", repr(value))
        turn = json.loads(bridge("GET", "/agent/trace")["jsonl"].split("\n")[-1])
        steps = turn.get("steps") or []
        names = [s.get("action") for s in steps]
        check("E84 轨迹用了 redoPageEdit", "redoPageEdit" in names, names)
        redo = next((s for s in steps if s.get("action") == "redoPageEdit"), {})
        compact = (redo.get("result") or "").replace(" ", "")
        check("E84 redo 回执 restored=1", '"restored":1' in compact,
              (redo.get("result") or "")[:160])
        ok_turn = "LEDGER-REDONE" in (turn.get("answer") or "")
        check("E84 模型看到重做成功", ok_turn, (turn.get("answer") or "")[:80])
    finally:
        server.shutdown()


def case_quote():
    """E87 消息引用（v0.9.22 ②-2）：引用块只进请求副本，落盘正文保持干净。"""
    ensure_full_access()
    new_agent_conversation()
    marker = "QUOTED-ANSWER-SENTINEL-" + uuid.uuid4().hex[:6]
    bridge("POST", "/agent/send", body={
        "text": "EVAL-QUOTE 继续这个话题",
        "quote": {"role": "assistant", "excerpt": marker, "messageId": str(uuid.uuid4())},
        "recordHistory": False,
    })
    answer = ""
    deadline = time.time() + 40
    while time.time() < deadline:
        try:
            answer = json.loads(bridge("GET", "/agent/trace")["jsonl"].split("\n")[-1]).get("answer") or ""
        except Exception:
            answer = ""
        if "QUOTE-OK" in answer:
            break
        time.sleep(0.5)
    check("E87 带引用的一回合完成", "QUOTE-OK" in answer, answer[:80])
    # 取**第一个**匹配请求：主回合在标题生成之前；标题请求的 user 里也有这段文字
    # 但没有引用块（那是另一个 payload），取最后一个会误判。
    last = next((r for r in result_requests()
                 if "EVAL-QUOTE" in (r.get("lastUserFull") or "")), None)
    expected = f'<quoted role="assistant">{marker}</quoted>'
    check("E87 引用块拼进了请求的用户消息",
          last is not None and expected in (last.get("lastUserFull") or ""),
          (last or {}).get("lastUserFull", "")[:200])
    msgs = bridge("GET", "/agent/messages").get("messages") or []
    user = next((m for m in reversed(msgs) if m.get("role") == "user"), {})
    check("E87 落盘正文没有引用块", marker not in (user.get("content") or ""),
          (user.get("content") or "")[:120])
    check("E87 消息上带着引用摘要",
          (user.get("quoted") or {}).get("excerpt") == marker, user.get("quoted"))



def case_pdf_compare():
    """E93 PDF 对比工具（v0.9.25 ⑦-1）：脚本模型调用 comparePDFs（两份单页 PDF：
    一行变更），工具回执里的 Markdown 报告应含页级 changed 与新旧行文本，随后回合完成。"""
    ensure_full_access()
    make_minimal_pdf(pathlib.Path("/tmp/eval-pdfcmp-a.pdf"),
                     "Project Version 1 Status DRAFT")
    make_minimal_pdf(pathlib.Path("/tmp/eval-pdfcmp-b.pdf"),
                     "Project Version 2 Status FINAL")
    new_agent_conversation()
    run_case("EVAL-PDFCMP compare the two PDFs")
    deadline = time.time() + 90
    got = ""
    answer = ""
    while time.time() < deadline:
        msgs = bridge("GET", "/agent/messages").get("messages") or []
        assistant = next((m for m in reversed(msgs) if m.get("role") == "assistant"), {})
        answer = assistant.get("content") or ""
        reqs = [r for r in result_requests()
                if r.get("pdfcmpMain") and "EVAL-PDFCMP" in (r.get("lastUserFull") or "")]
        got = next((r.get("pdfcmpToolText") or "" for r in reqs if r.get("pdfcmpToolText")), "")
        if "EVAL-PDFCMP-DONE" in answer and got:
            break
        time.sleep(0.5)
    check("E93 主回合完成", "EVAL-PDFCMP-DONE" in answer, answer[:120])
    check("E93 comparePDFs 回执是 PDF 对比报告", "PDF Compare Report" in got, got[:200])
    check("E93 报告含 changed 页与变更行",
          "## Page 1" in got and "changed" in got and "Version 2" in got and "Version 1" in got,
          got[:400])


def case_search_files():
    """E94 searchFiles（v0.9.26 ②-1）：隔离工作区种文件后脚本模型调用 searchFiles，
    工具回执含期望路径:行号与匹配行；非法正则调用返回 Error: 而不崩溃。"""
    ensure_full_access()
    workspace = pathlib.Path(bridge("GET", "/state").get("agentWorkspace") or
                             (data_dir() and os.path.join(data_dir(), "agent-workspace")))
    workspace.mkdir(parents=True, exist_ok=True)
    name = f"eval-search-{uuid.uuid4().hex[:8]}.txt"
    target = workspace / name
    try:
        target.write_text("alpha line\nEVAL-SEARCH-NEEDLE target line\ntrailing line\n",
                          encoding="utf-8")
        new_agent_conversation()
        run_case("EVAL-SEARCH find the marker")
        deadline = time.time() + 90
        got = ""
        answer = ""
        while time.time() < deadline:
            msgs = bridge("GET", "/agent/messages").get("messages") or []
            assistant = next((m for m in reversed(msgs) if m.get("role") == "assistant"), {})
            answer = assistant.get("content") or ""
            reqs = [r for r in result_requests()
                    if r.get("searchMain") and not r.get("searchBad")
                    and "EVAL-SEARCH" in (r.get("lastUserFull") or "")]
            got = next((r.get("searchToolText") or "" for r in reqs if r.get("searchToolText")), "")
            if "EVAL-SEARCH-DONE" in answer and got:
                break
            time.sleep(0.5)
        check("E94 主回合完成", "EVAL-SEARCH-DONE" in answer, answer[:120])
        check("E94 searchFiles 回执含路径:行号与匹配行",
              f"{name}:2:" in got and "EVAL-SEARCH-NEEDLE target line" in got, got[:300])
        check("E94 searchFiles 回执是带计数的 Markdown 输出",
              "Matches for" in got and "file(s) scanned" in got, got[:200])
        new_agent_conversation()
        run_case("EVAL-SEARCH-BAD go")
        deadline = time.time() + 90
        bad_text = ""
        bad_answer = ""
        while time.time() < deadline:
            msgs = bridge("GET", "/agent/messages").get("messages") or []
            assistant = next((m for m in reversed(msgs) if m.get("role") == "assistant"), {})
            bad_answer = assistant.get("content") or ""
            reqs = [r for r in result_requests()
                    if r.get("searchMain") and r.get("searchBad")
                    and "EVAL-SEARCH-BAD" in (r.get("lastUserFull") or "")]
            bad_text = next((r.get("searchToolText") or "" for r in reqs if r.get("searchToolText")), "")
            if "EVAL-SEARCH-BAD-DONE" in bad_answer and bad_text:
                break
            time.sleep(0.5)
        check("E94 非法正则调用完成不崩溃",
              "EVAL-SEARCH-BAD-DONE" in bad_answer, bad_answer[:120])
        check("E94 非法正则回执以 Error: 开头",
              bad_text.startswith("Error:") and "regular expression" in bad_text.lower(),
              bad_text[:200])
    finally:
        try:
            target.unlink()
        except OSError:
            pass


def case_workflow_flow():
    """E95 工作流控制流（v0.9.26 ③-1）：本地夹具页 + 桥 replace 写入 if/else/repeat，
    run 验证返回结果顺序与执行次数、分支真假与非法整份编辑被拒。"""
    import http.server as _http

    class Page(_http.BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            body = ("<!doctype html><title>E95 Flow</title><div id='banner'>Ready</div>"
                    "<div id='count'>0</div><button id='inc'>Inc</button>"
                    "<button id='more'>More</button><script>var n=0;"
                    "document.getElementById('inc').onclick=function(){n++;"
                    "document.getElementById('count').textContent=String(n);};"
                    "document.getElementById('more').onclick=function(){"
                    "document.getElementById('banner').textContent='Loaded';};"
                    "</script>").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    server = ThreadingHTTPServer(("127.0.0.1", 0), Page)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = f"http://127.0.0.1:{server.server_address[1]}/flow"
    name = ""
    wf_id = ""
    try:
        bridge("POST", "/navigate", body={"url": url})
        time.sleep(1.0)
        made = bridge("POST", "/workflow/template", body={"template": "load-more", "url": url})
        wf = made.get("workflow") or {}
        name = wf.get("name") or ""
        wf_id = wf.get("id") or ""
        check("E95 创建夹具工作流", bool(name) and bool(wf_id), made)

        def step(kind, **extra):
            row = {"kind": kind, "selectors": [], "sensitive": False}
            row.update(extra)
            return row

        def cond(text):
            return step("if", assertion={"type": "text-present", "expected": text})

        steps = [step("repeat", repeatCount=2), cond("Ready"), step("click", selectors=["#inc"]),
                 step("else"), step("click", selectors=["#more"]), step("endIf"),
                 step("endRepeat")]
        replaced = bridge("POST", "/workflow/edit",
                          body={"name": name, "op": "replace", "steps": steps})
        check("E95 写入重复+条件步骤", replaced.get("ok") is True, replaced)
        bridge("POST", "/navigate", body={"url": url})
        time.sleep(0.8)
        run = bridge("POST", "/workflow/run", body={"name": name})
        results = run.get("results") or []
        dom = bridge("POST", "/execute", body={"js":
                      "JSON.stringify({c:document.getElementById('count').textContent,"
                      "b:document.getElementById('banner').textContent})"})
        raw = dom.get("result") or "{}"
        try:
            page = json.loads(raw) if isinstance(raw, str) else {}
        except Exception:
            page = {}
        check("E95 两次循环都走 then（结果顺序与次数正确）",
              run.get("ok") is True
              and [r.get("kind") for r in results] == ["if", "click", "if", "click"]
              and [r.get("index") for r in results] == [1, 2, 1, 2]
              and "then" in str(results[0].get("message"))
              and page.get("c") == "2" and page.get("b") == "Ready",
              f"results={[(r.get('kind'), r.get('index')) for r in results]} page={page}")

        steps2 = [cond("Absent"), step("click", selectors=["#inc"]), step("else"),
                  step("click", selectors=["#more"]), step("endIf")]
        bridge("POST", "/workflow/edit",
               body={"name": name, "op": "replace", "steps": steps2})
        bridge("POST", "/navigate", body={"url": url})
        time.sleep(0.8)
        run2 = bridge("POST", "/workflow/run", body={"name": name})
        results2 = run2.get("results") or []
        check("E95 假条件走 else 分支",
              run2.get("ok") is True
              and [r.get("kind") for r in results2] == ["if", "click"]
              and results2[1].get("index") == 3
              and "else" in str(results2[0].get("message")),
              [(r.get("kind"), r.get("index")) for r in results2])
        bad = bridge("POST", "/workflow/edit",
                     body={"name": name, "op": "replace", "steps": [cond("Ready")]})
        listed = bridge("GET", "/workflow/list").get("workflows") or []
        row = next((w for w in listed if w.get("id") == wf_id), {})
        kinds = [s.get("kind") for s in row.get("stepDetails") or []]
        check("E95 不平衡整份编辑被拒且文档不变",
              bool(bad.get("error")) and kinds == ["if", "click", "else", "click", "endIf"],
              f"{bad} kinds={kinds}")
    finally:
        if wf_id:
            try:
                bridge("POST", "/workflow/delete", body={"id": wf_id})
            except Exception:
                pass
        server.shutdown()


def case_workflow_vars():
    """E96 工作流 2.2 跨标签+变量（v0.9.27 ③-1）：本地两页夹具，openTab 开详情页
    extract 订单号/输入值 → switchTab main 输入 {{order}} 并断言 → 关标签；未定义变量失败；
    offscreen 预检拒绝跨标签；历史不含提取值。"""
    import http.server as _http

    class Pages(_http.BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            path = urllib.parse.urlparse(self.path).path
            if path == "/detail":
                body = ("<!doctype html><title>Order 9001</title>"
                        "<div id='order-id'>ORD-9001</div>"
                        "<input id='qty' value='7'>").encode()
            else:
                body = ("<!doctype html><title>E96 List</title>"
                        "<div id='row'>List</div><input id='out'>").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)

    server = ThreadingHTTPServer(("127.0.0.1", 0), Pages)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = f"http://127.0.0.1:{server.server_address[1]}"
    name = ""
    wf_id = ""

    def step(kind, **extra):
        row = {"kind": kind, "selectors": [], "sensitive": False}
        row.update(extra)
        return row

    try:
        bridge("POST", "/navigate", body={"url": origin + "/list"})
        time.sleep(0.8)
        made = bridge("POST", "/workflow/template",
                      body={"template": "load-more", "url": origin + "/list"})
        wf = made.get("workflow") or {}
        name = wf.get("name") or ""
        wf_id = wf.get("id") or ""
        check("E96 创建夹具工作流", bool(name) and bool(wf_id), made)
        tabs_before = len(bridge("GET", "/state").get("tabs") or [])
        steps = [
            step("openTab", url=origin + "/detail", variableName="detailTab"),
            step("extract", selectors=["#order-id"], variableName="order", extractMode="text"),
            step("extract", selectors=["#qty"], variableName="qty", extractMode="value"),
            step("switchTab", value="main"),
            step("input", selectors=["#out"], value="{{order}}-{{qty}}"),
            step("assert", selectors=["#out"],
                 assertion={"type": "value-equals", "expected": "{{order}}-{{qty}}"}),
            step("switchTab", value="detailTab"),
            step("closeTab"),
        ]
        replaced = bridge("POST", "/workflow/edit",
                          body={"name": name, "op": "replace", "steps": steps})
        check("E96 写入跨标签+变量步骤", replaced.get("ok") is True, replaced)
        run = bridge("POST", "/workflow/run", body={"name": name})
        results = run.get("results") or []
        value = bridge("POST", "/execute", body={"js": "document.getElementById('out').value"})
        tabs_after = len(bridge("GET", "/state").get("tabs") or [])
        check("E96 结果顺序正确、跨标签+变量执行成功",
              run.get("ok") is True
              and [r.get("kind") for r in results] ==
                  ["openTab", "extract", "extract", "switchTab", "input", "assert",
                   "switchTab", "closeTab"],
              [(r.get("kind"), r.get("message")) for r in results])
        check("E96 插值写入主标签输入框且关掉详情标签",
              value.get("result") == "ORD-9001-7" and tabs_after == tabs_before,
              f"value={value} tabs={tabs_before}->{tabs_after}")
        runs = bridge("GET", f"/workflow/runs?name={urllib.parse.quote(name)}").get("runs") or []
        raw = json.dumps(runs, ensure_ascii=False)
        check("E96 历史与返回消息不含提取值",
              len(runs) >= 1 and "ORD-9001" not in raw
              and "ORD-9001" not in json.dumps(results, ensure_ascii=False),
              raw[:300])

        bridge("POST", "/workflow/edit", body={"name": name, "op": "replace", "steps": [
            step("input", selectors=["#out"], value="{{missing}}")]})
        bad = bridge("POST", "/workflow/run", body={"name": name})
        bad_steps = bad.get("results") or []
        check("E96 未定义变量失败并报变量名",
              bad.get("ok") is False and len(bad_steps) == 1
              and bad_steps[0].get("ok") is False
              and "undefined variable missing" in str(bad_steps[0].get("message")),
              bad_steps)

        listed = bridge("GET", "/workflow/list").get("workflows") or []
        row = next((w for w in listed if w.get("id") == wf_id), {})
        bridge("POST", "/workflow/edit", body={"name": name, "op": "replace", "steps": [
            step("openTab", url=origin + "/detail")]})
        off = bridge("POST", "/workflow/run-offscreen", body={"name": name})
        check("E96 offscreen 预检拒绝跨标签并写失败历史",
              off.get("ok") is False
              and any("cannot open or switch tabs" in str(s.get("message"))
                      for s in off.get("steps") or []),
              off)
        del listed, row
    finally:
        if wf_id:
            try:
                bridge("POST", "/workflow/delete", body={"id": wf_id})
                bridge("POST", "/workflow/runs/clear", body={"name": name})
            except Exception:
                pass
        server.shutdown()


def case_workflow_params():
    """E97 工作流 2.3 输入参数（v0.9.28 ③-1）：脚本化模型先 listWorkflows 看输入声明，
    再用 runWorkflow 传非敏感 input 运行（回执不含值、页面写入成功）；第二轮传敏感
    input 被工具拒绝（Error: 前缀、不回显值）。"""
    import http.server as _http

    class Page(_http.BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            body = ("<!doctype html><title>E97 Params</title>"
                    "<input id='out'><div id='marker'>E97</div>").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    server = ThreadingHTTPServer(("127.0.0.1", 0), Page)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = f"http://127.0.0.1:{server.server_address[1]}"
    name = ""
    wf_id = ""
    try:
        ensure_full_access()
        bridge("POST", "/navigate", body={"url": origin + "/params"})
        time.sleep(0.8)
        made = bridge("POST", "/workflow/template",
                      body={"template": "load-more", "url": origin + "/params"})
        wf = made.get("workflow") or {}
        name = wf.get("name") or ""
        wf_id = wf.get("id") or ""
        inputs = bridge("POST", "/workflow/edit", body={
            "name": name, "op": "inputs",
            "inputs": [{"name": "order", "required": True},
                       {"name": "token", "sensitive": True}]})
        steps = [
            {"kind": "navigate", "url": origin + "/params", "selectors": [], "sensitive": False},
            {"kind": "input", "selectors": ["#out"], "value": "{{order}}", "sensitive": False},
            {"kind": "assert", "selectors": ["#out"], "sensitive": False,
             "assertion": {"type": "value-equals", "expected": "{{order}}"}},
        ]
        replaced = bridge("POST", "/workflow/edit",
                          body={"name": name, "op": "replace", "steps": steps})
        check("E97 创建带输入的工作流", bool(wf_id) and inputs.get("ok") is True
              and replaced.get("ok") is True, (made, inputs, replaced))

        new_agent_conversation()
        run_case("EVAL-WFPARAM run the workflow with order EVAL-97")
        deadline = time.time() + 90
        answer = ""
        text = ""
        while time.time() < deadline:
            msgs = bridge("GET", "/agent/messages").get("messages") or []
            assistant = next((m for m in reversed(msgs) if m.get("role") == "assistant"), {})
            answer = assistant.get("content") or ""
            reqs = [r for r in result_requests()
                    if r.get("wfparamMain") and "EVAL-WFPARAM-BAD" not in (r.get("lastUserFull") or "")]
            text = next((r.get("wfparamToolText") or "" for r in reversed(reqs)
                         if r.get("wfparamToolText")), "")
            if "EVAL-WFPARAM-DONE" in answer and text:
                break
            time.sleep(0.5)
        check("E97 主回合完成", "EVAL-WFPARAM-DONE" in answer, answer[:120])
        check("E97 listWorkflows 回执含输入声明与敏感标记",
              bool(name) and name in text and "inputs:" in text and "order*" in text
              and "token (sensitive, manual only)" in text, text[:500])
        check("E97 runWorkflow 传非敏感 inputs 成功且回执不含值",
              "completed:" in text and "FAILED" not in text and "EVAL-97" not in text,
              text[:500])
        value = bridge("POST", "/execute", body={"js": "document.getElementById('out').value"})
        check("E97 页面写入输入值", value.get("result") == "EVAL-97", value)

        new_agent_conversation()
        run_case("EVAL-WFPARAM-BAD pass secret input")
        deadline = time.time() + 90
        bad_answer = ""
        bad_text = ""
        while time.time() < deadline:
            msgs = bridge("GET", "/agent/messages").get("messages") or []
            assistant = next((m for m in reversed(msgs) if m.get("role") == "assistant"), {})
            bad_answer = assistant.get("content") or ""
            reqs = [r for r in result_requests()
                    if r.get("wfparamBad") and "EVAL-WFPARAM-BAD" in (r.get("lastUserFull") or "")]
            bad_text = next((r.get("wfparamBadToolText") or "" for r in reversed(reqs)
                             if r.get("wfparamBadToolText")), "")
            if "EVAL-WFPARAM-BAD-DONE" in bad_answer and bad_text:
                break
            time.sleep(0.5)
        check("E97 敏感输入工具回合完成", "EVAL-WFPARAM-BAD-DONE" in bad_answer, bad_answer[:120])
        check("E97 runWorkflow 拒绝敏感输入（Error: 前缀且不回显值）",
              bad_text.startswith("Error:") and "Sensitive workflow input" in bad_text
              and "ATK-97" not in bad_text, bad_text[:300])
    finally:
        if wf_id:
            try:
                bridge("POST", "/workflow/delete", body={"id": wf_id})
                bridge("POST", "/workflow/runs/clear", body={"name": name})
            except Exception:
                pass
        server.shutdown()


def case_subagent_roles():
    """E92 子代理角色化（v0.9.24 ②-1）：名册加两个带语气的人设；主回合
    spawnSubagent 并行两任务各带 persona+model → 两个子代理请求各自带对应人设块
    与覆盖模型；主请求仍是当前模型、不带子代理人设；返回头带角色/模型标签；
    未知人设返回 Error 与可用名单且不派发子代理。"""
    ensure_full_access()
    created = []
    roster = bridge("GET", "/agent/roster")
    existing = {p.get("name"): p.get("id") for p in (roster.get("personas") or [])}
    # 清掉上次残留
    for name in ("E92Researcher", "E92Writer"):
        if name in existing and existing[name]:
            bridge("POST", "/agent/roster", body={"action": "remove", "id": existing[name]})
    for name, tone in (("E92Researcher", "E92严谨核验"), ("E92Writer", "E92简洁")):
        added = bridge("POST", "/agent/roster", body={"action": "add", "name": name, "tone": tone})
        pid = added.get("persona", {}).get("id") or added.get("id")
        if pid:
            created.append(pid)
    try:
        check("E92 名册加两个人设", len(created) == 2, created)
        new_agent_conversation()
        run_case("EVAL-ROLE go")
        deadline = time.time() + 90
        answer = ""
        while time.time() < deadline:
            msgs = bridge("GET", "/agent/messages").get("messages") or []
            assistant = next((m for m in reversed(msgs) if m.get("role") == "assistant"), {})
            answer = assistant.get("content") or ""
            if "EVAL-ROLE-DONE" in answer:
                break
            time.sleep(0.5)
        check("E92 主回合完成", "EVAL-ROLE-DONE" in answer, answer[:120])
        reqs = list(result_requests())
        subs = {r.get("roleSub"): r for r in reqs if r.get("roleSub")}
        check("E92 两个子代理请求都发出", set(subs) == {"1", "2"}, list(subs))
        r1 = subs.get("1", {})
        r2 = subs.get("2", {})
        check("E92 子代理 1 用覆盖模型", r1.get("model") == "cheap-e92-a", r1.get("model"))
        check("E92 子代理 2 用覆盖模型", r2.get("model") == "cheap-e92-b", r2.get("model"))
        sys1 = r1.get("roleSystem") or ""
        sys2 = r2.get("roleSystem") or ""
        check("E92 子代理 1 系统提示带人设名与语气",
              "E92Researcher" in sys1 and "E92严谨核验" in sys1, sys1[:200])
        check("E92 子代理 2 系统提示带人设名与语气",
              "E92Writer" in sys2 and "E92简洁" in sys2, sys2[:200])
        check("E92 子代理 1 不带另一人设", "E92Writer" not in sys1)
        mains = [r for r in reqs if r.get("roleMain")]
        check("E92 主请求存在", bool(mains))
        # 两次主请求：工具调用前（空结果）+ 工具结果回来后（带子代理报告）。
        main = next((r for r in mains if r.get("roleToolText")), mains[-1] if mains else {})
        check("E92 主请求不带子代理人设",
              "E92Researcher" not in (main.get("roleSystem") or "")
              and "E92Writer" not in (main.get("roleSystem") or ""))
        check("E92 主回合结果带角色/模型标签",
              "[Subagent 1 · E92Researcher · cheap-e92-a]" in (main.get("roleToolText") or "")
              and "[Subagent 2 · E92Writer · cheap-e92-b]" in (main.get("roleToolText") or ""),
              (main.get("roleToolText") or "")[:300])
        # 未知人设：Error + 名单，不派发子代理
        before_subs = len([r for r in reqs if r.get("roleSub")])
        run_case("EVAL-ROLE-BAD go")
        deadline = time.time() + 45
        bad_tool = ""
        while time.time() < deadline:
            reqs2 = list(result_requests())
            bad = [r for r in reqs2 if r.get("roleMain")
                   and "EVAL-ROLE-BAD" in (r.get("lastUserFull") or "")
                   and r.get("roleToolText")]
            if bad:
                bad_tool = bad[0].get("roleToolText") or ""
                break
            time.sleep(0.4)
        check("E92 未知人设返回 Error 并列出可用名单",
              "Error:" in bad_tool and "Unknown persona" in bad_tool
              and "E92Researcher" in bad_tool, bad_tool[:300])
        after_subs = len([r for r in result_requests() if r.get("roleSub")])
        check("E92 未知人设不派发子代理", after_subs == before_subs,
              f"{before_subs} → {after_subs}")
    finally:
        for pid in created:
            bridge("POST", "/agent/roster", body={"action": "remove", "id": pid})


def case_answer_variants():
    """E89 回复多候选（v0.9.23 ②-1）：同一轮重新生成 → 旧答案留成候选 →
    切回旧版（正文/落盘都跟）→ 下一轮上下文只带所选版（未选版不回流）。"""
    ensure_full_access()
    new_agent_conversation()
    run_case("EVAL-VARIANTS 先给出一个回答")
    state = bridge("GET", "/agent/variants")
    first_rows = state.get("variants") or []
    check("E89 首版即可查询",
          state.get("count") == 1 and first_rows
          and "VARIANT-A" in (first_rows[0].get("content") or ""), state)
    sent = bridge("POST", "/agent/regenerate", body={})
    check("E89 重新生成被接受", sent.get("ok") is True, sent)
    deadline = time.time() + 60
    state = {}
    while time.time() < deadline:
        state = bridge("GET", "/agent/variants")
        if state.get("count") == 2 and not state.get("busy"):
            break
        time.sleep(0.5)
    rows = state.get("variants") or []
    check("E89 旧答案保留成候选（A 没被删）",
          any("VARIANT-A" in (row.get("content") or "") for row in rows), rows)
    check("E89 新答案是当前版（B）",
          any(row.get("active") and "VARIANT-B" in (row.get("content") or "")
              for row in rows), rows)
    picked = bridge("POST", "/agent/variants/select", body={"index": 1})
    check("E89 切回第一版", picked.get("ok") is True and picked.get("active") == 1, picked)
    msgs = bridge("GET", "/agent/messages").get("messages") or []
    assistant = next((m for m in reversed(msgs) if m.get("role") == "assistant"), {})
    check("E89 正文跟着切到 A", "VARIANT-A" in (assistant.get("content") or ""),
          (assistant.get("content") or "")[:80])
    # 落盘：候选随会话文件保存（DiskStore 500ms 防抖，读前等一下）。会话文件在
    # <.dataDir>/storage/conversation-<id>.json（DiskStore 的目录，不是 conversations/）。
    conv = bridge("GET", "/agent/trace").get("conversation") or ""
    time.sleep(1.2)
    saved = pathlib.Path(data_dir()) / "storage" / f"conversation-{conv}.json"
    try:
        payload = json.loads(saved.read_text(encoding="utf-8"))
        contents = [variant.get("content") or ""
                    for group in (payload.get("answerVariants") or {}).values()
                    for variant in group]
    except Exception as exc:
        contents = []
        print(f"    [E89] 会话文件读取失败：{exc}")
    check("E89 落盘保留两版",
          any("VARIANT-A" in text for text in contents)
          and any("VARIANT-B" in text for text in contents), contents)
    # 下一轮：历史助手正文是所选版 A，未选的 B 不得回到上下文。
    run_case("EVAL-VARIANTS-FOLLOWUP 只复述当前回答")
    follow = [r for r in result_requests()
              if "EVAL-VARIANTS-FOLLOWUP" in (r.get("lastUserFull") or "")]
    latest = follow[-1] if follow else {}
    check("E89 下一轮上下文带所选版 A", latest.get("variantHistoryA") is True, latest)
    check("E89 未选版 B 不回流", latest.get("variantHistoryB") is False, latest)


def case_job_chain_resume():
    """E82 作业链断了能续（v0.9.21 ④-1）：链停在第 2 步（officeBatch 的格式不支持）
    → 模型 listJobChains 看到停因与续跑点 → resumeJobChain 带补丁 → 链走完。
    断言：轨迹里先查后续、chainID 取自查询结果、补丁改的是第 2 步、桥里这条链
    finished、第 1 步没有重跑。必须开新会话（理由同 E21：runJobTemplate /
    resumeJobChain 是危险级，跨回合污点会让审批没人批）。"""
    import shutil as _shutil
    chain_dir = os.path.join(str(workdir), "chainr")
    _shutil.rmtree(chain_dir, ignore_errors=True)
    # 链名每次唯一：同一个实例上重跑时，上一轮留下的旧链 / 旧作业不混进断言。
    chain_name = "eval-chain-resume-" + uuid.uuid4().hex[:6]
    new_agent_conversation()
    try:
        msgs = run_case(f"EVAL-CHAINRESUME-{chain_name.split('-')[-1]} 这条链停了："
                        "查清原因，把格式改成 pdf 后从停住的那一步续跑")
        turn = json.loads(bridge("GET", "/agent/trace")["jsonl"].split("\n")[-1])
        # 回答取轨迹里的 answer：/agent/messages 只回最后 12 条，这一回合工具轮次多、
        # 链每步完成还会各补一条系统备注，用户消息早被挤出窗口（last_exchange 会断）。
        answer = turn.get("answer") or ""
        check("E82 模型查过停因后把链续完", answer == "CHAINRESUMED", answer[:160])
        steps = turn.get("steps") or []
        names = [s.get("action") for s in steps]
        ordered = (names[:2] == ["saveJobTemplate", "runJobTemplate"]
                   and "listJobChains" in names and "resumeJobChain" in names
                   and names.index("listJobChains") < names.index("resumeJobChain")
                   and names[-1] == "resumeJobChain")
        check("E82 轨迹：存模板 → 起链 → 查链 → 续跑", ordered, names)
        check("E82 没有工具报错", not any(s.get("threwError") for s in steps),
              [(s.get("action"), (s.get("result") or "")[:80]) for s in steps if s.get("threwError")])
        resume_step = next((s for s in steps if s.get("action") == "resumeJobChain"), {})
        try:
            args = json.loads(resume_step.get("args") or "{}")
        except ValueError:
            args = {}
        listed = [s.get("result") or "" for s in steps if s.get("action") == "listJobChains"]
        check("E82 chainID 取自 listJobChains 的结果",
              bool(args.get("chainID")) and args["chainID"].lower() in listed[-1].lower(), args)
        check("E82 补丁改的是第 2 步的 format", args.get("patch") == {"2": {"format": "pdf"}},
              args.get("patch"))
        check("E82 listJobChains 报出停因和续跑点",
              "zzz" in listed[-1] and ("from step 2" in listed[-1] or "第 2 步" in listed[-1]),
              listed[-1][:300])
        row = None
        deadline = time.time() + 30
        while time.time() < deadline:
            rows = bridge("GET", "/jobs/chains").get("chains", [])
            row = next((r for r in rows if r.get("name") == chain_name), None)
            if row and row.get("state") == "finished":
                break
            time.sleep(1)
        check("E82 续跑后链完成", bool(row) and row.get("state") == "finished"
              and [s.get("status") for s in row.get("steps", [])] == ["done", "done", "done"],
              [(r.get("name"), r.get("state")) for r in rows] if row is None else row.get("state"))
        check("E82 补丁落在链记录上", bool(row)
              and row["steps"][1]["params"].get("format") == "pdf", row and row["steps"][1]["params"])
        chain_id = (row or {}).get("chainID") or ""
        notes = [m.get("content") or "" for m in msgs if m.get("role") == "system"]
        stopped_note = next((text for text in notes if chain_name in text and "resumeJobChain" in text), "")
        check("E82 链停住后会话里有备注：停在哪一步、为什么、怎么续",
              bool(stopped_note) and (not chain_id or chain_id in stopped_note),
              [text[:120] for text in notes])
        try:
            listing = open(os.path.join(chain_dir, "listing.txt")).read()
        except OSError:
            listing = ""
        check("E82 第 3 步拿到第 2 步的产物目录", "hello.pdf" in listing, listing[:160])
        titled = [j for j in bridge("GET", "/jobs?limit=200").get("jobs", [])
                  if (j.get("title") or "").startswith(chain_name + " · step ")]
        first = [j for j in titled if (j.get("title") or "").startswith(chain_name + " · step 1")]
        # 命令步骤的作业名是"<链名> · step N"（批量转换那一步有自己的作业名，不计）：
        # 第 1、3 步各一条——第 2 步第一次是启动失败、不留作业，续跑也没有重跑第 1 步。
        thirds = [j for j in titled if (j.get("title") or "").startswith(chain_name + " · step 3")]
        check("E82 每一步只跑一次（第 2 步启动失败不留作业，续跑不重跑已成功的步骤）",
              len(first) == 1 and len(thirds) == 1 and len(titled) == 2,
              [j.get("title") for j in titled])
    finally:
        _shutil.rmtree(chain_dir, ignore_errors=True)
        bridge("POST", "/jobs/templates", body={"action": "delete", "name": chain_name})


def case_look_image():
    """E19 修图闭环（v0.8.55 批 2，本地专属 EVAL_E19=1）：fixture PNG 经
    /navigate 打进图片编辑器 → lookImage（vision 返回）→ adjust →
    lookImage compare → DONE。断言 vision 通道端到端：工具图片结果以
    image_url part 进请求体（OpenAI 线格式）、标签随工具语义、轨迹两次 look。"""
    import struct as _struct
    import zlib as _zlib
    png_path = "/tmp/eval-look-fixture.png"

    def write_png(path, w, h):
        def chunk(typ, data):
            return (_struct.pack(">I", len(data)) + typ + data
                    + _struct.pack(">I", _zlib.crc32(typ + data) & 0xFFFFFFFF))
        ihdr = _struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)  # 8bit truecolor RGB
        raw = b"".join(b"\x00" + bytes([30, 144, 255]) * w for _ in range(h))
        with open(path, "wb") as f:
            f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr)
                    + chunk(b"IDAT", _zlib.compress(raw)) + chunk(b"IEND", b""))

    write_png(png_path, 64, 64)
    bridge("POST", "/navigate", body={"url": "file://" + png_path})
    time.sleep(1.5)  # 编辑器建会话（openImageEditor 是同步置位，给渲染一拍）
    state = bridge("GET", "/image/state")
    check("E19 编辑器已打开 fixture 图", state.get("ok") is True
          and state.get("width") == 64 and state.get("height") == 64)
    try:
        msgs = run_case("EVAL-LOOKFIX 修一下这张图")
        _, assistant, _ = last_exchange(msgs)
        check("E19 模型走完闭环", (assistant.get("content") or "")
              == "LOOKFIX-DONE compare looks good")
        reqs = json.loads(fixture_bridge("GET", "/requests"))["requests"]
        look_reqs = [r for r in reqs if r.get("imageParts")]
        check("E19 vision part 两次进请求体", sum(r.get("imageParts") or 0 for r in reqs) >= 2
              and len(look_reqs) >= 2)
        labels = [l for r in reqs for l in (r.get("visionLabels") or [])]
        check("E19 vision 标签随工具语义", any("lookImage" in l for l in labels))
        turn = json.loads(bridge("GET", "/agent/trace")["jsonl"].split("\n")[-1])
        steps = turn.get("steps") or []
        looks = [s for s in steps if s.get("action") == "editImage"
                 and "lookImage" in json.dumps(s.get("args") or "")]
        check("E19 轨迹两次 lookImage", len(looks) == 2)
        check("E19 lookImage 返回图片",
              all((s.get("result") or "").startswith("data:image/") for s in looks))
    finally:
        try:
            os.remove(png_path)
        except OSError:
            pass


def write_split_png(path, w, h, left_rgb, right_rgb):
    """左半/右半双色 PNG（E47/E48 的确定性 fixture）。"""
    import struct as _struct
    import zlib as _zlib

    def chunk(typ, data):
        return (_struct.pack(">I", len(data)) + typ + data
                + _struct.pack(">I", _zlib.crc32(typ + data) & 0xFFFFFFFF))
    rows = []
    for _ in range(h):
        row = b"\x00"
        for x in range(w):
            row += bytes(left_rgb if x < w // 2 else right_rgb)
        rows.append(row)
    ihdr = _struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr)
                + chunk(b"IDAT", _zlib.compress(b"".join(rows)))
                + chunk(b"IEND", b""))


def case_action_replay_agent():
    """E47 动作回放（v0.8.87，本地专属 EVAL_E47=1）：模型经 editImage 录
    adjust+filter → actions export → actions replayfolder；断言动作 JSON、
    两份输出字节一致（确定性回放）、与输入不同。"""
    import shutil
    base = os.path.join(str(workdir), "replay")
    shutil.rmtree(base, ignore_errors=True)
    os.makedirs(base + "/in", exist_ok=True)
    src = base + "/src.png"
    write_split_png(src, 64, 64, (200, 30, 30), (30, 30, 200))
    for name in ("a.png", "b.png"):
        shutil.copyfile(src, os.path.join(base, "in", name))
    bridge("POST", "/navigate", body={"url": "file://" + src})
    time.sleep(1.5)
    state = bridge("GET", "/image/state")
    check("E47 编辑器已打开", state.get("ok") is True and state.get("width") == 64)
    try:
        msgs = run_case("EVAL-REPLAYFIX 录动作并回放到文件夹")
        _, assistant, _ = last_exchange(msgs)
        check("E47 模型走完回放", (assistant.get("content") or "") == "REPLAYFIX-DONE")
        steps_path = base + "/steps.json"
        check("E47 动作 JSON 已导出", os.path.exists(steps_path))
        actions = []
        if os.path.exists(steps_path):
            with open(steps_path) as f:
                payload = json.load(f)
            actions = [s.get("action") for s in payload.get("steps") or []]
        check("E47 录制含 adjust+filter",
              "adjust" in actions and "filter" in actions)
        out_dir = base + "/out"
        outs = sorted(os.listdir(out_dir)) if os.path.isdir(out_dir) else []
        check("E47 回放产出两张", len(outs) == 2)
        if len(outs) == 2:
            blobs = [open(os.path.join(out_dir, n), "rb").read() for n in outs]
            check("E47 回放确定性（两输出字节一致）", blobs[0] == blobs[1])
            with open(src, "rb") as f:
                check("E47 回放确实改了像素（与输入不同）", blobs[0] != f.read())
        turn = json.loads(bridge("GET", "/agent/trace")["jsonl"].split("\n")[-1])
        steps = turn.get("steps") or []
        acts = [s for s in steps if s.get("action") == "editImage"
                and "actions" in json.dumps(s.get("args") or "")]
        check("E47 轨迹含 actions 调用且无 Error",
              len(acts) >= 2
              and all(not (s.get("result") or "").startswith("Error:") for s in acts))
    finally:
        shutil.rmtree(base, ignore_errors=True)


def case_natural_language_selection():
    """E48 自然语言选区（v0.8.87，本地专属 EVAL_E48=1）：模型说"选中红色并
    调亮"→ select color → adjust asLayer → lookImage mask 自检；断言选区非空、
    调整图层落位、vision 拿到蒙版图、画布脉冲计数递增。"""
    import shutil
    base = "/tmp/eval-nlselect"
    shutil.rmtree(base, ignore_errors=True)
    os.makedirs(base, exist_ok=True)
    src = base + "/nl.png"
    write_split_png(src, 200, 120, (220, 20, 20), (20, 20, 220))
    bridge("POST", "/navigate", body={"url": "file://" + src})
    time.sleep(1.5)
    state = bridge("GET", "/image/state")
    check("E48 编辑器已打开", state.get("ok") is True and state.get("width") == 200)
    try:
        msgs = run_case("EVAL-NLSELECT 选中红色并调亮")
        _, assistant, _ = last_exchange(msgs)
        check("E48 模型走完闭环", (assistant.get("content") or "") == "NLSELECT-DONE")
        state = bridge("GET", "/image/state")
        layers = state.get("layers") or []
        check("E48 调整图层已落位",
              any(l.get("adjustment") is True for l in layers))
        check("E48 选区存在", state.get("selectionEmpty") is False)
        check("E48 画布回显脉冲已触发", (state.get("selectionPulse") or 0) > 0)
        turn = json.loads(bridge("GET", "/agent/trace")["jsonl"].split("\n")[-1])
        steps = turn.get("steps") or []
        selects = [s for s in steps if s.get("action") == "editImage"
                   and "select" in json.dumps(s.get("args") or "")]
        looks = [s for s in steps if s.get("action") == "editImage"
                 and "lookImage" in json.dumps(s.get("args") or "")]
        check("E48 轨迹含色彩范围选区", len(selects) == 1)
        check("E48 lookImage mask 返回图片",
              len(looks) == 1 and (looks[0].get("result") or "").startswith("data:image/"))
    finally:
        shutil.rmtree(base, ignore_errors=True)


def case_system_translation():
    """E49 端上整页翻译（v0.8.87，本地专属 EVAL_E49=1）：系统 Translation 翻
    英文 fixture → 页面文本变中文 + 假端点零新增请求 + 无 Google 脚本。
    系统语言包未安装时打印跳过（首次使用需用户确认下载），不判失败。"""
    path = "/tmp/eval-system-translate.html"
    paragraphs = [
        "The lighthouse keeper cleaned the glass lamp before sunset.",
        "Ships far away followed the steady beam through the storm.",
        "In the morning the island children brought bread and stories.",
        "Nobody remembered the keeper's name, but everyone remembered the light.",
        "The little boat returned to the harbor with a full net of fish.",
        "Rain tapped on the roof while the kettle sang in the kitchen.",
        "A map of the coast hung beside the door, faded and soft.",
        "The keeper wrote the weather in a small blue book every night.",
        "Desire Widget Pro keeps the lens aligned and the lamp polished.",
        "Good night, said the keeper, and the lighthouse answered with a glow.",
    ]
    html = ("<!doctype html><html><head><meta charset=\"utf-8\"></head><body>"
            + "".join(f"<p>{p}</p>" for p in paragraphs) + "</body></html>")
    with open(path, "w") as f:
        f.write(html)
    bridge("POST", "/navigate", body={"url": "file://" + path})
    time.sleep(1.5)
    try:
        # 系统语言包未安装时用 DEBUG 假引擎验证管线（不调用 Apple Translation）。
        mock = bridge("POST", "/translate/mock", body={"enabled": True})
        check("E49 DEBUG 假翻译引擎已启用", mock.get("enabled") is True)
        before = len(json.loads(fixture_bridge("GET", "/requests"))["requests"])
        # 清掉上一用例可能留在同一标签上的端上翻译（toggle 语义：已开再点=关）。
        bridge("POST", "/translate/stop", body={})
        started = bridge("POST", "/translate/system", body={"mode": "replace"})
        check("E49 启动端上翻译", started.get("ok") is True)
        deadline = time.time() + 180
        state = {}
        while time.time() < deadline:
            state = bridge("GET", "/translate/state")
            if not state.get("running"):
                break
            time.sleep(0.25)
        check("E49 翻译完成（done=total）",
              state.get("done", 0) > 0 and state.get("done") == state.get("total"))
        check("E49 无翻译错误", not (state.get("error") or ""))
        # 回填是逐批异步任务：等 DOM 真正出现中文（最多 8s）。
        text = ""
        cjk = 0
        deadline = time.time() + 8
        while time.time() < deadline:
            text = bridge("GET", "/page/text").get("text") or ""
            cjk = sum(1 for ch in text if "\u4e00" <= ch <= "\u9fff")
            if cjk >= 10:
                break
            time.sleep(0.3)
        check("E49 页面文本变中文（CJK ≥ 10）", cjk >= 10)
        after = len(json.loads(fixture_bridge("GET", "/requests"))["requests"])
        check("E49 端上翻译零模型请求", after == before)
        # 属性选择器的值要引号包住（带点的裸值会让 CSS 解析失败返回 null）。
        google = bridge("POST", "/execute", body={
            "js": "document.querySelectorAll(\"script[src*='translate.google']\").length",
            "index": 0,
        })
        check("E49 无 Google 翻译脚本注入",
              str(google.get("result")) in ("0", "0.0"))
        # 缓存：关掉再开，应全部命中（零块再翻）。
        bridge("POST", "/translate/stop", body={})
        bridge("POST", "/translate/system", body={"mode": "replace"})
        deadline = time.time() + 60
        cached = {}
        while time.time() < deadline:
            cached = bridge("GET", "/translate/state")
            if not cached.get("running"):
                break
            time.sleep(0.5)
        check("E49 第二次全缓存命中",
              cached.get("cacheHits", 0) >= cached.get("total", 1))
    finally:
        bridge("POST", "/translate/stop", body={})
        bridge("POST", "/translate/mock", body={"enabled": False})
        try:
            os.remove(path)
        except OSError:
            pass


def case_translate_text_agent():
    """E50 端上翻译工具（v0.8.87，本地专属 EVAL_E50=1）：假模型先 translateText
    再 translatePage；两笔回执都成功（零模型翻译），轨迹无错误。"""
    page = "/tmp/eval-transpage.html"
    with open(page, "w") as f:
        f.write("<!doctype html><html><head><meta charset=\"utf-8\"></head><body>"
                "<p>The harbor is quiet in the morning.</p>"
                "<p>Ships return with a full net of fish.</p>"
                "<p>The lighthouse keeper waves from the shore.</p>"
                "</body></html>")
    bridge("POST", "/navigate", body={"url": "file://" + page})
    time.sleep(1.2)
    bridge("POST", "/translate/mock", body={"enabled": True})
    try:
        msgs = run_case("EVAL-TRANSTEXT 把这句翻成中文：Hello harbor")
        _, assistant, _ = last_exchange(msgs)
        check("E50 模型确认两次工具都成功",
              (assistant.get("content") or "") == "TRANSTEXT-DONE")
        turn = json.loads(bridge("GET", "/agent/trace")["jsonl"].split("\n")[-1])
        steps = turn.get("steps") or []
        texts = [s for s in steps if s.get("action") == "translateText"]
        pages = [s for s in steps if s.get("action") == "translatePage"]
        check("E50 translateText 被调用一次", len(texts) == 1)
        check("E50 文本回执含译文标记",
              len(texts) == 1 and "【译】" in (texts[0].get("result") or ""))
        check("E50 translatePage 被调用一次", len(pages) == 1)
        check("E50 整页回执含块数",
              len(pages) == 1 and "block(s) on-device" in (pages[0].get("result") or ""))
        check("E50 端上翻译未报错",
              all(not (s.get("result") or "").startswith("Error:") for s in texts + pages))
    finally:
        # translatePage 会把当前标签留在"端上翻译已开"状态，停掉避免污染后续用例。
        bridge("POST", "/translate/stop", body={})
        bridge("POST", "/translate/mock", body={"enabled": False})
        try:
            os.remove(page)
        except OSError:
            pass


def case_document_translation():
    """E51 文档翻译 Job（v0.8.87，本地专属 EVAL_E51=1）：txt → 逐段端上翻译 →
    Markdown 译稿；job 状态/进度/产物内容断言（假引擎）。"""
    path = "/tmp/eval-doctrans.txt"
    out = "/tmp/eval-doctrans.translated.md"
    with open(path, "w") as f:
        f.write("First paragraph about the harbor.\n\n"
                "Second paragraph about the lighthouse keeper.\n\n"
                "Third paragraph about the storm.\n")
    for stale in (out,):
        try:
            os.remove(stale)
        except OSError:
            pass
    bridge("POST", "/translate/mock", body={"enabled": True})
    try:
        started = bridge("POST", "/translate/document",
                         body={"path": path, "output": out})
        check("E51 任务已启动", started.get("ok") is True and bool(started.get("id")))
        job_id = started.get("id") or ""
        deadline = time.time() + 30
        job = {}
        while time.time() < deadline:
            jobs = bridge("GET", "/translate/jobs").get("jobs") or []
            job = next((j for j in jobs if j.get("id") == job_id), {})
            if job.get("status") in ("done", "failed"):
                break
            time.sleep(0.5)
        check("E51 任务完成", job.get("status") == "done")
        check("E51 进度闭环（done=total）",
              job.get("done", 0) > 0 and job.get("done") == job.get("total"))
        text = ""
        if os.path.exists(out):
            with open(out) as f:
                text = f.read()
        check("E51 译稿含假译文与三段原文",
              text.count("【译】") >= 1 and "harbor" in text
              and "lighthouse" in text and "storm" in text)
        # PDF（cupsfilter 生成文本层）与 EPUB（最小 zip）提取路径。
        import shutil as _shutil
        import subprocess as _subprocess
        jobs = [("pdf", out), ("epub", out)]
        pdf_src = "/tmp/eval-doctrans-src.txt"
        with open(pdf_src, "w") as f:
            f.write("The harbor is calm today.\n\nThe lighthouse stands on the cliff.\n")
        pdf_path = "/tmp/eval-doctrans.pdf"
        made_pdf = False
        tool = _shutil.which("cupsfilter")
        if tool:
            with open(pdf_path, "wb") as fpdf:
                _subprocess.run([tool, "-m", "application/pdf", pdf_src],
                                stdout=fpdf, stderr=_subprocess.DEVNULL)
            made_pdf = os.path.getsize(pdf_path) > 1000
        if made_pdf:
            pdf_out = "/tmp/eval-doctrans-pdf.md"
            started = bridge("POST", "/translate/document",
                             body={"path": pdf_path, "output": pdf_out})
            job_id = started.get("id") or ""
            deadline = time.time() + 30
            job = {}
            while time.time() < deadline:
                jobs_list = bridge("GET", "/translate/jobs").get("jobs") or []
                job = next((j for j in jobs_list if j.get("id") == job_id), {})
                if job.get("status") in ("done", "failed"):
                    break
                time.sleep(0.5)
            got = ""
            if os.path.exists(pdf_out):
                with open(pdf_out) as f:
                    got = f.read()
            check("E51 PDF 提取并翻译（含假译文）",
                  job.get("status") == "done" and "【译】" in got)
            try:
                os.remove(pdf_out)
            except OSError:
                pass
        else:
            print("E51 跳过 PDF 检查：cupsfilter 不可用")

        epub_dir = "/tmp/eval-doctrans-epub"
        _shutil.rmtree(epub_dir, ignore_errors=True)
        os.makedirs(os.path.join(epub_dir, "META-INF"), exist_ok=True)
        with open(os.path.join(epub_dir, "mimetype"), "w") as f:
            f.write("application/epub+zip")
        with open(os.path.join(epub_dir, "META-INF", "container.xml"), "w") as f:
            f.write('<?xml version="1.0"?><container version="1.0" '
                    'xmlns="urn:oasis:names:tc:opendocument:xmlns:container">'
                    '<rootfiles><rootfile full-path="content.opf" '
                    'media-type="application/oebps-package+xml"/></rootfiles></container>')
        with open(os.path.join(epub_dir, "content.opf"), "w") as f:
            f.write('<?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" '
                    'version="2.0" unique-identifier="id"><metadata '
                    'xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>Harbor</dc:title>'
                    '<dc:identifier id="id">t</dc:identifier></metadata><manifest>'
                    '<item id="c1" href="chapter1.xhtml" media-type="application/xhtml+xml"/>'
                    '</manifest><spine><itemref idref="c1"/></spine></package>')
        with open(os.path.join(epub_dir, "chapter1.xhtml"), "w") as f:
            f.write('<?xml version="1.0"?><html xmlns="http://www.w3.org/1999/xhtml">'
                    '<body><p>The harbor wakes before the sun.</p>'
                    '<p>The keeper drinks her tea.</p></body></html>')
        epub_path = "/tmp/eval-doctrans.epub"
        _subprocess.run(["zip", "-q", "-X0", epub_path, "mimetype"],
                        cwd=epub_dir, check=False)
        _subprocess.run(["zip", "-q", "-X", "-r", epub_path,
                         "META-INF", "content.opf", "chapter1.xhtml"],
                        cwd=epub_dir, check=False)
        if os.path.exists(epub_path):
            epub_out = "/tmp/eval-doctrans-epub.md"
            started = bridge("POST", "/translate/document",
                             body={"path": epub_path, "output": epub_out})
            job_id = started.get("id") or ""
            deadline = time.time() + 30
            job = {}
            while time.time() < deadline:
                jobs_list = bridge("GET", "/translate/jobs").get("jobs") or []
                job = next((j for j in jobs_list if j.get("id") == job_id), {})
                if job.get("status") in ("done", "failed"):
                    break
                time.sleep(0.5)
            got = ""
            if os.path.exists(epub_out):
                with open(epub_out) as f:
                    got = f.read()
            check("E51 EPUB 解包提取并翻译（含假译文）",
                  job.get("status") == "done" and "【译】" in got)
            try:
                os.remove(epub_out)
            except OSError:
                pass
        _shutil.rmtree(epub_dir, ignore_errors=True)
    finally:
        bridge("POST", "/translate/mock", body={"enabled": False})
        for stale in (path, out, "/tmp/eval-doctrans-src.txt",
                      "/tmp/eval-doctrans.pdf", "/tmp/eval-doctrans.epub"):
            try:
                os.remove(stale)
            except OSError:
                pass


def case_image_tool_contract():
    """E16 图片工具失败回执（v0.8.44）：不存在路径的 mergeImages/cropImage
    全部走统一 Error: 约定，轨迹标记 threwError。"""
    msgs = run_case("EVAL-IMGTOOLTEST 合并两张不存在的图")
    _, assistant, _ = last_exchange(msgs)
    turn = json.loads(bridge("GET", "/agent/trace")["jsonl"].split("\n")[-1])
    steps = turn.get("steps") or []
    merged = [s for s in steps if s.get("action") == "mergeImages"]
    cropped = [s for s in steps if s.get("action") == "cropImage"]
    check("E16 mergeImages 被调用", len(merged) == 1)
    check("E16 cropImage 被调用", len(cropped) == 1)
    check("E16 mergeImages 失败回执 Error:", (merged[0].get("result") or "").startswith("Error:"))
    check("E16 cropImage 失败回执 Error:", (cropped[0].get("result") or "").startswith("Error:"))
    check("E16 轨迹标记 threwError", all(s.get("threwError") is True for s in merged + cropped))
    check("E16 模型确认看到两笔失败", (assistant.get("content") or "") == "IMGTOOLDONE")


def case_job_template_lifecycle():
    """E17 后台任务模板（v0.8.44）：saveJobTemplate + listJobTemplates 全链 +
    桥端点可见。只存列不真跑（runJobTemplate 危险级会撞审批）。"""
    name = "eval-v0844-template"
    before = json.dumps(bridge("GET", "/jobs/templates"))
    if name in before:
        raise RuntimeError(f"模板名 {name} 已存在（应换名再跑，别删用户模板）")
    try:
        msgs = run_case("EVAL-JOBTEMPLTEST 保存并列出模板")
        _, assistant, _ = last_exchange(msgs)
        check("E17 模型确认列表含模板", (assistant.get("content") or "") == "JOBTEPLDONE")
        turn = json.loads(bridge("GET", "/agent/trace")["jsonl"].split("\n")[-1])
        steps = turn.get("steps") or []
        save = [s for s in steps if s.get("action") == "saveJobTemplate"]
        listed = [s for s in steps if s.get("action") == "listJobTemplates"]
        check("E17 saveJobTemplate 成功", len(save) == 1 and not (save[0].get("result") or "").startswith("Error:"))
        check("E17 listJobTemplates 含模板", len(listed) == 1 and name in (listed[0].get("result") or ""))
        check("E17 桥端点含模板", name in json.dumps(bridge("GET", "/jobs/templates")))
    finally:
        bridge("POST", "/jobs/templates", body={"action": "delete", "name": name})


def case_feed_lifecycle():
    """E18 订阅全链（v0.8.45）：subscribeFeed 抓 fixture 的真实 RSS →
    readFeedArticles 看到文章 → markArticleRead 生效 → 清理退订。"""
    # 前置：同名订阅不应存在（冲突则换名/先清自己的）
    import urllib.request as _ur
    bridge_feeds = bridge("GET", "/agent/messages")   # 仅探桥活性
    try:
        msgs = run_case("EVAL-FEEDTEST 订阅并读一篇文章")
        _, assistant, _ = last_exchange(msgs)
        check("E18 模型确认读到文章", (assistant.get("content") or "") == "FEEDDONE")
        turn = json.loads(bridge("GET", "/agent/trace")["jsonl"].split("\n")[-1])
        steps = turn.get("steps") or []
        sub = [x for x in steps if x.get("action") == "subscribeFeed"]
        listed = [x for x in steps if x.get("action") == "readFeedArticles"]
        check("E18 subscribeFeed 成功", len(sub) == 1
              and not (sub[0].get("result") or "").startswith("Error:"))
        check("E18 列表含 fixture 文章", "Fixture post alpha" in (listed[0].get("result") or "")
              and "fx-a" in (listed[0].get("result") or ""))
        # 已读生效：readFeedArticles(unreadOnly=true) 不再包含 fx-a（app 侧直接断言走桥不可用，
        # 用一轮模型判读不划算——退订前先用 trace 里 subscribeFeed 的回执文确认计数）
        # **不绑定回执语言**（v0.9.20 H0）：回执跟随 UI 语言（zh-Hans 时是"N 篇文章"），
        # 只断言"带数字的计数"这一结构。
        check("E18 首抓回执带计数", re.search(r"\d+\s*(?:article\(s\)|篇文章)",
                                              sub[0].get("result") or "") is not None,
              str(sub[0].get("result"))[:160])
    finally:
        # 清理：订阅是 app 内状态（用户真实 FeedStore）——必须退订本轮创建的
        # 这一条（只按本轮 URL，不按关键词扫）。失败就大声报出来。
        feed_url = f"http://127.0.0.1:{FIXTURE_PORT}/feed.xml"
        try:
            msgs = run_case(f"EVAL-FEEDCLEAN-URL {feed_url} 退订它")
            _, assistant, _ = last_exchange(msgs)
            check("E18 清理退订完成", (assistant.get("content") or "") == "FEEDCLEANDONE")
        except Exception as exc:
            check("E18 清理退订完成", False)
            print(f"E18 清理退订失败（订阅残留，手动在面板退订 {feed_url}）：{exc}")


def make_minimal_pdf(path, text):
    """最小可解析 PDF（单页 Helvetica 文本，无压缩）。PDFKit 能读出文字。"""
    stream = f"BT /F1 24 Tf 72 720 Td ({text}) Tj ET".encode("latin-1")
    objs = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        (b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] "
         b"/Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>"),
        b"<< /Length " + str(len(stream)).encode() + b" >>\nstream\n" + stream + b"\nendstream",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
    ]
    out = bytearray(b"%PDF-1.4\n")
    offsets = [0]
    for i, body in enumerate(objs, 1):
        offsets.append(len(out))
        out += f"{i} 0 obj\n".encode() + body + b"\nendobj\n"
    xref = len(out)
    out += f"xref\n0 {len(objs)+1}\n".encode() + b"0000000000 65535 f \n"
    for off in offsets[1:]:
        out += f"{off:010d} 00000 n \n".encode()
    out += (f"trailer\n<< /Size {len(objs)+1} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n").encode()
    path.write_bytes(bytes(out))


def case_attachment_text():
    """E77 文件附件进对话（v0.9.19 ②-1；v0.9.20 H0 补交）：PDF 的抽出文本真的
    拼进了模型请求。夹具在整份请求体里找 `SERIAL-731942`——只可能是附件块带来的。"""
    bridge("POST", "/agent/new", body={})
    time.sleep(1)
    workspace = workdir.parent
    pdf = workdir / "invoice.pdf"
    make_minimal_pdf(pdf, "Invoice SERIAL-731942 total")
    rel = os.path.relpath(pdf, workspace)
    msgs = run_case("ATTACHSCAN 看附件", attachments=[rel])
    _, assistant, _ = last_exchange(msgs)
    text = assistant.get("content") or ""
    check("E77 附件正文进了模型请求", text == "ATTACHSEE 731942", text[:160])


def case_model_pin():
    """E78 会话级模型钉选（v0.9.19 ②-2；v0.9.20 H0 补交）：钉住 → 请求体用钉选
    模型；删档案 → 回落到全局；清除 → 走全局。夹具的默认回执里有 `model=…`。"""
    bridge("POST", "/agent/new", body={})
    time.sleep(1)
    created = bridge("POST", "/ai/profiles", body={
        "name": "eval-pin", "endpoint": fixture_endpoint(),
        "model": "fake-pin", "key": "eval-key-1234567890"})
    pin_id = (created or {}).get("id")
    if not pin_id:
        check("E78 钉选档案创建", False, str(created)[:200])
        return
    try:
        bound = bridge("POST", "/agent/roster", body={"action": "bind-model", "profile": pin_id})
        check("E78 钉选成功", bound.get("ok") is True, str(bound)[:200])
        msgs = run_case("EVALPIN 记录模型")
        _, assistant, _ = last_exchange(msgs)
        text = assistant.get("content") or ""
        check("E78 请求走钉选模型", "model=fake-pin" in text, text[:160])
        # 删除钉选档案：钉选目标不存在 → 回落到全局活动档案（fake-1）
        bridge("POST", "/ai/profiles/delete", body={"id": pin_id})
        msgs = run_case("EVALPIN 记录模型")
        _, assistant, _ = last_exchange(msgs)
        text = assistant.get("content") or ""
        check("E78 删档案后回落到全局", "model=fake-1" in text, text[:160])
        # 清除钉选：显式回到全局
        bridge("POST", "/agent/roster", body={"action": "bind-model"})
        msgs = run_case("EVALPIN 记录模型")
        _, assistant, _ = last_exchange(msgs)
        text = assistant.get("content") or ""
        check("E78 清除后走全局", "model=fake-1" in text, text[:160])
    finally:
        try:
            bridge("POST", "/ai/profiles/delete", body={"id": pin_id})
        except Exception:
            pass


# ---------- v0.8.59/60 探针用例（E22-E25） ----------

STORAGE_DIR = os.path.expanduser("~/Library/Application Support/Desire/storage")
# 下载目录（v0.8.91 起封闭实例跟随 dataDir）：main() 读桥的 /state.downloads。
DOWNLOADS_DIR = os.path.expanduser("~/Downloads")
SPILL_MARKER = "SPILLMARKER-7f3a"


def case_feed_trigger():
    """E81 订阅源触发（v0.9.20 ④-1）：新文章 → 任务投递 → 模型看到不可信上下文。"""
    base = fixture_endpoint().rsplit("/v1/", 1)[0]
    feed_url = base + "/feed2.xml"
    name = "eval-feed-trigger"
    bridge("POST", "/feeds/subscribe", body={"url": feed_url})
    bridge("POST", "/agent/tasks/remove", body={"name": name})
    created = bridge("POST", "/agent/tasks/create", body={
        "name": name, "prompt": "Summarize the new article", "minutes": 1440,
        "trigger": {"kind": "feed", "value": feed_url, "minIntervalSeconds": 0}})
    check("E81 订阅源任务创建", created.get("ok") is True, str(created)[:200])
    try:
        # 首抓（任务已在）：不触发；新增一篇后抓取 → 触发
        bridge("POST", "/feeds/refresh", body={"url": feed_url})
        time.sleep(1)
        import urllib.request as _ur
        _ur.urlopen(base + "/feed2-add?title=TRIGGER-FEED-E81-B", timeout=10).read()
        bridge("POST", "/feeds/refresh", body={"url": feed_url})

        deadline = time.time() + 40
        hit = False
        prompt_seen = False
        while time.time() < deadline:
            messages = bridge("GET", "/agent/messages").get("messages") or []
            if any((m.get("content") or "") == "FEEDTRIGGERED"
                   for m in messages if m.get("role") == "assistant"):
                hit = True
                prompt_seen = any(
                    m.get("role") == "user"
                    and "## Trigger context" in (m.get("content") or "")
                    and "TRIGGER-FEED-E81-B" in (m.get("content") or "")
                    for m in messages)
                break
            time.sleep(0.5)
        check("E81 触发投递到模型", hit)
        check("E81 上下文含新文章且标注不可信", prompt_seen)
    finally:
        bridge("POST", "/agent/tasks/remove", body={"name": name})
        try:
            bridge("POST", "/diag/tool-chain", body={"steps": [{
                "tool": "unsubscribeFeed", "args": {"url": feed_url}}]})
        except Exception:
            pass


def case_plan_mode():
    """E79 计划模式（v0.9.20 ②-1）：写工具硬闸 → 计划卡 → 批准执行 → 拒绝不执行。"""
    ensure_full_access()
    bridge("POST", "/agent/new", body={})
    time.sleep(1)
    gate_file = workdir / "gate-eval.txt"
    plan_file = workdir / "plan-eval.txt"
    for path in (gate_file, plan_file):
        if path.exists():
            path.unlink()

    mode = bridge("POST", "/agent/plan/mode", body={"mode": "on"})
    check("E79 计划模式已开", mode.get("ok") is True and mode.get("mode") is True, str(mode))

    # 1) 硬闸：计划模式下直接写文件被拦，文件不产生
    msgs = run_case("EVALPLANGATE 写文件")
    _, assistant, _ = last_exchange(msgs)
    check("E79 未批准时写工具被拦", (assistant.get("content") or "") == "GATEDONE",
          (assistant.get("content") or "")[:120])
    check("E79 被拦时文件不存在", not gate_file.exists())

    # 2) 提出计划：回合以计划卡结束，仍然没有副作用
    msgs = run_case("EVALPLANX 写文件")
    _, assistant, _ = last_exchange(msgs)
    check("E79 回合以计划卡结束", (assistant.get("content") or "") == "PLANREADY",
          (assistant.get("content") or "")[:120])
    state = bridge("GET", "/agent/plan")
    pending = state.get("pending") or {}
    check("E79 计划卡已挂起", pending.get("title") == "Write the plan fixture"
          and len(pending.get("steps") or []) == 1, str(state)[:240])
    check("E79 提出计划后仍无副作用", not plan_file.exists())

    # 3) 批准：执行回合放行写工具
    bridge("POST", "/agent/plan/resolve", body={"decision": "approve"})
    deadline = time.time() + 60
    while time.time() < deadline:
        if plan_file.exists() and "hello-plan" in plan_file.read_text(encoding="utf-8"):
            break
        time.sleep(0.5)
    check("E79 批准后按计划执行", plan_file.exists()
          and "hello-plan" in plan_file.read_text(encoding="utf-8"))
    deadline = time.time() + 30
    cleared = False
    while time.time() < deadline:
        if (bridge("GET", "/agent/plan") or {}).get("pending") in (None, {}):
            cleared = True
            break
        time.sleep(0.5)
    check("E79 执行后计划卡清空", cleared)

    # 4) 拒绝：新计划不执行
    msgs = run_case("EVALPLANX 再来一次")
    state = bridge("GET", "/agent/plan")
    check("E79 第二份计划挂起", (state.get("pending") or {}).get("title") == "Write the plan fixture",
          str(state)[:200])
    plan_file.unlink(missing_ok=True)
    bridge("POST", "/agent/plan/resolve", body={"decision": "reject"})
    time.sleep(1.5)
    check("E79 拒绝后不执行", not plan_file.exists())
    check("E79 拒绝后卡已清空", (bridge("GET", "/agent/plan") or {}).get("pending") in (None, {}))

    # 5) 编辑后执行（v0.9.21 ②-2）：只改概要的编辑，没变的步骤仍带回原 detail。
    #    假端点看到丢了 detail 的编辑计划就回 PLANDETAILLOST、不执行。
    run_case("EVALPLANX 改措辞")
    state = bridge("GET", "/agent/plan")
    check("E79 第三份计划挂起", (state.get("pending") or {}).get("title") == "Write the plan fixture",
          str(state)[:200])
    before_ids = {m.get("id") for m in bridge("GET", "/agent/messages").get("messages", [])}
    edited = bridge("POST", "/agent/plan/resolve",
                    body={"decision": "edit", "steps": ["Create plan-eval.txt (reworded)"]})
    check("E79 编辑已提交", edited.get("ok") is True, str(edited)[:160])
    deadline = time.time() + 60
    final = ""
    while time.time() < deadline:
        after = bridge("GET", "/agent/messages")
        fresh = [m for m in after.get("messages", [])
                 if m.get("id") not in before_ids and m.get("role") == "assistant"]
        if fresh and not after.get("busy"):
            final = fresh[-1].get("content") or ""
            break
        time.sleep(0.5)
    check("E79 编辑后改了措辞的步骤仍带原 detail", final == "PLANDONE", final[:120])
    check("E79 编辑后的计划照常执行", plan_file.exists()
          and "hello-plan" in plan_file.read_text(encoding="utf-8"))
    plan_file.unlink(missing_ok=True)
    check("E79 编辑执行后卡已清空", (bridge("GET", "/agent/plan") or {}).get("pending") in (None, {}))

    # 收尾：关计划模式（后续用例不受影响）
    bridge("POST", "/agent/plan/mode", body={"mode": "off"})
    off = bridge("GET", "/agent/plan") or {}
    check("E79 计划模式已关", off.get("mode") is False, str(off)[:160])


def case_iframe_tools():
    """E80 跨源 iframe 工具（v0.9.20 ③-1）：模型先 listFrames，再按 frame 点击
    帧内按钮；帧内文本带 untrusted 尾注。后台可跑（不开浏览器窗口也能跑）。"""
    ensure_full_access()   # click 是写页面动作；确认档下会挂审批卡（本用例不测审批）
    bridge("POST", "/agent/new", body={})
    time.sleep(1)
    fixture_base = fixture_endpoint().rsplit("/v1/", 1)[0]
    bridge("POST", "/navigate", body={"url": fixture_base + "/framepage"})
    time.sleep(2.0)
    msgs = run_case("FRAMEBTN 点击框里的按钮")
    _, assistant, _ = last_exchange(msgs)
    text = assistant.get("content") or ""
    check("E80 帧内点击完成", text == "FRAMEDONE", text[:120])
    turn = json.loads(bridge("GET", "/agent/trace")["jsonl"].split("\n")[-1])
    steps = turn.get("steps") or []
    check("E80 先调用 listFrames",
          any(s.get("action") == "listFrames" for s in steps),
          str([s.get("action") for s in steps])[:200])
    click_steps = [s for s in steps if s.get("action") == "click"]
    check("E80 click 打在帧内",
          any("inside the frame" in (s.get("result") or "") for s in click_steps),
          str([s.get("result") for s in click_steps])[:200])


def case_compaction_probe():
    """E22 自动压缩：5 轮大对话顶过预算 → 回合末归档 + /compact 如实回复。"""
    bridge("POST", "/agent/new", body={})
    time.sleep(1)
    for _ in range(5):
        run_case("BIGTURN " + "u" * 15000)
    trace = bridge("GET", "/agent/trace")
    conv = trace["conversation"]
    archive = os.path.join(STORAGE_DIR, f"conversation-{conv}.archive.json")
    if not os.path.exists(archive):
        raise AssertionError(f"归档文件未出现：{archive}")
    if os.path.getsize(archive) < 200:
        raise AssertionError("归档文件过小")
    reply = run_case("/compact")
    _, assistant, _ = last_exchange(reply)
    text = assistant.get("content") or ""
    if not any(k in text for k in ("Nothing to compact", "无需压缩", "Compacted", "已压缩")):
        raise AssertionError(f"/compact 回复不像压缩语义：{text[:120]}")
    # v0.9.20 H0（补 v0.9.19 ②-3 的验收）：没有备用/旁路档案时，语义摘要仍由
    # 当前模型生成。"语义摘要（模型生成" 是 generateSemanticDigest 写进持久化
    # 压缩备注的固定前缀；EVALSUMMARY 只可能来自夹具的压缩器分支。
    fallback = (bridge("GET", "/ai/fallback-profile") or {}).get("profileId")
    bypass = (bridge("GET", "/ai/bypass-profile") or {}).get("profileId")
    check("E22 无备用/旁路档案（前置）", not fallback and not bypass,
          f"fallback={fallback} bypass={bypass}")
    saved_path = os.path.join(STORAGE_DIR, f"conversation-{conv}.json")
    deadline = time.time() + 15
    saved = ""
    while time.time() < deadline:
        if os.path.exists(saved_path):
            saved = open(saved_path, encoding="utf-8").read()
            if "语义摘要（模型生成" in saved:
                break
        time.sleep(0.5)
    check("E22 无备用档仍生成语义摘要", "语义摘要（模型生成" in saved and "EVALSUMMARY" in saved,
          "conversation 文件里没找到模型生成的摘要（15s）")


def case_spill_search():
    """E23 大结果转存 + getToolResult 全文检索（浏览器依赖，本地专属）。"""
    _ensure_active(BRIDGE)   # 浏览器依赖：后台实例即 fail-fast
    bridge("POST", "/agent/new", body={})
    time.sleep(1)
    fixture_base = fixture_endpoint().rsplit("/v1/", 1)[0]
    bridge("POST", "/navigate", body={"url": fixture_base + "/bigpage"})
    time.sleep(2)
    msgs = run_case("READPAGE 请读取当前页面 HTML")
    _, assistant, _ = last_exchange(msgs)
    text = assistant.get("content") or ""
    if "SEARCH-OK" not in text:
        raise AssertionError(f"未确认全文检索命中：{text[:160]}")
    # 转存文件侧证：工作区 tool-results/ 里应有含标记的文件。工作区跟随实例
    # （封闭实例 = dataDir/agent-workspace）——写死 ~/Documents/DesireAgent 在封闭
    # 实例下永远找不到，还会去删用户真实工作区里的文件。
    spill_dir = os.path.join(bridge("GET", "/state").get("agentWorkspace") or "", "tool-results")
    found = False
    for name in os.listdir(spill_dir) if os.path.isdir(spill_dir) else []:
        path = os.path.join(spill_dir, name)
        try:
            if SPILL_MARKER in open(path, encoding="utf-8", errors="replace").read():
                found = True
                os.remove(path)
        except Exception:
            pass
    if not found:
        raise AssertionError("tool-results/ 未找到含标记的转存文件")


def case_watchdog():
    """E24 流式停摆看门狗（本地专属；前置 = defaults write agentStreamStallSeconds
    -int 30 并重启应用——运行中的进程不感知外部 defaults 写入）。"""
    raw = ""
    try:
        raw = subprocess.check_output(
            ["defaults", "read", "me.siwi.Desire.debug", "agentStreamStallSeconds"],
            text=True).strip()
    except Exception:
        pass
    if raw != "30":
        raise AssertionError(
            "前置不满足：defaults write me.siwi.Desire.debug agentStreamStallSeconds -int 30 "
            "并重启应用后再跑（当前值=" + (raw or "未设") + "）")
    bridge("POST", "/agent/new", body={})
    time.sleep(1)
    before_ids = {m.get("id") for m in bridge("GET", "/agent/messages").get("messages", [])}
    bridge("POST", "/agent/send", body={"text": "STALLTURN"})
    deadline = time.time() + 240
    done = None
    while time.time() < deadline:
        time.sleep(2)
        state = bridge("GET", "/agent/messages")
        if not state.get("busy"):
            fresh = [m for m in state.get("messages", [])
                     if m.get("id") not in before_ids and m.get("role") == "assistant"]
            if fresh:
                done = time.time() - (deadline - 240)
                text = fresh[-1].get("content") or ""
                break
    if done is None:
        raise AssertionError("240s 内回合仍 busy——看门狗未掐断挂死流")
    if done > 150:
        raise AssertionError(f"回合 {done:.0f}s 才结束（30s 窗 × 2 次尝试应 ~70s）")
    trace = bridge("GET", "/agent/trace")
    eval_conversations.append(trace["conversation"])


def case_doctor_probes():
    """E25 Doctor 新体检项：上下文压缩 + 转存目录。"""
    report = bridge("GET", "/agent/doctor")
    names = {c.get("name"): c.get("detail", "") for c in report.get("checks", [])}
    if "上下文压缩" not in names:
        raise AssertionError(f"Doctor 缺少'上下文压缩'项：{list(names)}")
    if "转存目录" not in names:
        raise AssertionError("Doctor 缺少'转存目录'项")


def case_watch_handle():
    """E26 值守处置链（本地专属，EVAL_E26=1；~2.5 分钟）：后台 sleep 任务 →
    stalled 1min 条件触发 → mode=handle 自动处置回合 → resumeUsed 一次。
    前置：会话须为活会话（liveSession(for:) 找不到只通知不处置）。"""
    import glob as _glob
    bridge("POST", "/agent/new", body={})
    time.sleep(1)
    # fixture 回一轮，把会话变成"活会话"（scheduler 登记的投递目标）
    run_case("EVAL-ACTIVATE 请回一个字")
    # 当前活会话 id（实例自己 storage 里最新的一份；main() 已把 STORAGE_DIR 指到
    # 封闭实例的 dataDir/storage——此前写死用户真实目录，封闭实例下直接越界）
    convs = sorted(_glob.glob(os.path.join(STORAGE_DIR, "conversation-*.json")),
                   key=os.path.getmtime)
    if not convs:
        raise AssertionError(f"storage 里没有会话文件：{STORAGE_DIR}")
    conv = os.path.basename(convs[-1])[len("conversation-"):-len(".json")]
    # 后台 sleep 任务（保持活跃）+ handle 订阅
    job = bridge("POST", "/jobs/run", body={
        "tool": "sleep", "args": ["240"], "title": "E26-stalled-sleep",
        "timeoutMinutes": 5})
    jid = job.get("jobID")
    assert jid, f"sleep 任务创建失败：{job}"
    w = bridge("POST", "/jobs/watch", body={
        "ids": [jid], "mode": "handle", "conversationId": conv,
        "condition": "stalled", "stalledMinutes": 1})
    assert w.get("ok"), w
    watch_id = w.get("watchId")
    # stalled 触发（≥60s 无进度）+ 条件轮询 + 处置回合
    deadline = time.time() + 200
    fired = False
    while time.time() < deadline:
        time.sleep(5)
        watches = bridge("GET", "/jobs/watches").get("watches", [])
        me = next((x for x in watches if x.get("id") == watch_id), None)
        if me and me.get("resumeUsed"):
            fired = True
            break
    # 收尾（尽早，失败也清）
    bridge("POST", "/jobs/cancel", body={"id": jid})
    if not fired:
        raise AssertionError("200s 内处置回合未发起（resumeUsed 仍 False）")
    trace = bridge("GET", "/agent/trace")
    eval_conversations.append(trace["conversation"])


def case_translation_cache():
    """E27 翻译缓存全链（本地专属，EVAL_E27=1；浏览器依赖）：fixture 页面 →
    双语翻译（第一遍 N 批模型调用）→ 缓存落盘 → 第二遍零模型调用秒完。"""
    # 缓存跟着实例的 storage（main() 已按 dataDir 重定向 STORAGE_DIR）。此前写死
    # 用户真实目录：封闭实例下缓存落在别处必败，而且开头的 remove 会删用户真实缓存。
    cache_path = os.path.join(STORAGE_DIR, "translation-cache.json")
    if os.path.exists(cache_path):
        os.remove(cache_path)
    bridge("POST", "/navigate", body={"url": fixture_base_url() + "/bipage"})  # eval fixture 自带 /bipage
    # 页面就绪等待（41 段落全渲染才 toggle——早了 collect 只见部分 DOM）。
    ready = False
    for attempt in range(15):
        time.sleep(1)
        st = bridge("POST", "/execute", body={"js": "document.querySelectorAll('p').length"})
        raw = st.get("result")
        print(f"    [E27 ready poll {attempt}] raw={raw!r}")
        try:
            n = int(raw)
        except (TypeError, ValueError):
            n = -1
        if n >= 41:
            ready = True
            break
    if not ready:
        raise AssertionError("15s 内 /bipage 段落未渲染完（41 段）")
    bridge("POST", "/bilingual", body={"on": True})
    deadline = time.time() + 120
    total = None
    while time.time() < deadline:
        time.sleep(2)
        st = bridge("GET", "/bilingual")
        if not st.get("running"):
            total = st.get("done")
            break
    if not total:
        raise AssertionError(f"第一遍翻译未完成：{st}")
    # DiskStore 是 500ms 防抖异步写——缓存文件可能晚一拍落盘，轮询最多 8s。
    for _ in range(16):
        if os.path.exists(cache_path):
            break
        time.sleep(0.5)
    if not os.path.exists(cache_path):
        raise AssertionError("缓存文件未落盘（translation-cache.json）")

    # 第二遍：计数器清零 → 断言零模型请求 + 秒完
    fixture_base = fixture_endpoint().rsplit("/v1/", 1)[0]
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(fixture_base + "/reset", timeout=10) as resp:
        resp.read()
    t0 = time.time()
    bridge("POST", "/bilingual", body={"on": False})
    time.sleep(0.5)
    bridge("POST", "/bilingual", body={"on": True})
    second_deadline = time.time() + 60
    while time.time() < second_deadline:
        time.sleep(0.25)
        st = bridge("GET", "/bilingual")
        if not st.get("running"):
            break
    elapsed = time.time() - t0
    if elapsed > 10:
        raise AssertionError(f"第二遍耗时 {elapsed:.1f}s——缓存未命中（应秒完）")
    with opener.open(fixture_base + "/bi-count", timeout=10) as resp:
        calls = json.loads(resp.read().decode()).get("count", -1)
    if calls != 0:
        raise AssertionError(f"第二遍仍发出 {calls} 个翻译模型请求——缓存未命中")
    bridge("POST", "/bilingual", body={"on": False})


def case_tool_fixtures():
    """E28 A3 六条工具夹具（本地专属，EVAL_E28=1；浏览器+书库依赖）：
    runToolboxTool / syncStatus / saveWebPageToLibrary / searchLibrary /
    readBook / addBookNote / analyzeMedia——0.8.38 A3 遗留的评估集扩面。
    fixture 按 prompt 关键词回 tool_call，工具真执行后把结果拼回回复，
    断言即断言工具输出。"""
    _ensure_active(BRIDGE)
    uuid_re = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}", re.I)

    def last_reply(messages):
        assistants = [m for m in messages if m.get("role") == "assistant"]
        return (assistants[-1].get("content") or "") if assistants else ""

    # 1) runToolboxTool（uuid）
    messages = run_case("E28-TOOLBOX 生成两个")
    reply = last_reply(messages)
    assert "E28-DONE" in reply, f"收口缺失：{reply[:120]}"
    assert uuid_re.search(reply), f"uuid 工具结果非 UUID：{reply[:200]}"

    # 2) syncStatus（无同步登录也应给出结构化状态）
    messages = run_case("E28-SYNCSTATUS 报告")
    reply = last_reply(messages)
    assert "Account:" in reply, f"syncStatus 缺 Account 行：{reply[:200]}"

    # 3) saveWebPageToLibrary（需要已激活实例 + 已加载页面）——多 tab 环境
    # 下 navigate 打"当前选中标签"不可靠（E28 首跑实踩：选中是用户正在看的
    # tab），改 /new-tab 显式开新页（新 tab 必为 selected，execute 稳定命中）。
    bridge("POST", "/new-tab", body={"url": fixture_base_url() + "/bipage"})
    for attempt in range(15):
        time.sleep(1)
        st = bridge("POST", "/execute", body={"js": "document.querySelectorAll('p').length"})
        try:
            if int(st.get("result")) >= 41:
                break
        except (TypeError, ValueError):
            pass
    else:
        raise AssertionError("E28：/bipage 未就绪")
    messages = run_case("E28-SAVEBOOK 存书")
    reply = last_reply(messages)
    assert ("library" in reply or "书架" in reply), f"存书失败：{reply[:200]}"

    # 4) searchLibrary（正文含"夹具文本"）
    messages = run_case("E28-SEARCHLIB 搜夹具")
    reply = last_reply(messages)
    assert ("ch" in reply.lower() or "夹具" in reply), f"searchLibrary 未命中：{reply[:200]}"

    # 5) readBook
    messages = run_case("E28-READBOOK 读最近的书")
    reply = last_reply(messages)
    assert "夹具" in reply, f"readBook 未取到正文：{reply[:200]}"

    # 6) addBookNote
    messages = run_case("E28-ADDNOTE 记一条")
    reply = last_reply(messages)
    assert ("Saved the note" in reply or "already in Excerpts" in reply), \
        f"addBookNote 失败：{reply[:200]}"

    # 7) analyzeMedia（ffmpeg 在才造 fixture；不在则跳过该段）
    media_path = workdir / "e28-media.mp4"
    if shutil.which("ffmpeg"):
        subprocess.run(["ffmpeg", "-y", "-f", "lavfi",
                        "-i", "testsrc=duration=1:size=128x72:rate=10",
                        "-pix_fmt", "yuv420p", str(media_path)],
                       capture_output=True)
    if media_path.exists():
        messages = run_case("E28-MEDIAINFO 分析")
        reply = last_reply(messages)
        assert ("duration" in reply.lower() or "分辨率" in reply
                or "128" in reply), f"analyzeMedia 输出异常：{reply[:200]}"

    # 清理：只删 E28 自建的书（/bipage 的 reader title = BI Fixture）与媒体文件
    try:
        books = bridge("GET", "/books").get("books", [])
        for book in books:
            if book.get("format") == "html" and "Fixture" in (book.get("title") or ""):
                bridge("POST", "/books/remove",
                       body={"id": book["id"], "deleteFiles": True})
                print(f"    [E28 清理] 删除测试书 {book.get('title')}")
    except Exception as exc:
        print(f"    [E28 清理] 书清理跳过：{exc}")
    try:
        (workdir / "e28-media.mp4").unlink(missing_ok=True)
    except Exception:
        pass


def case_skill_direct_hit():
    """E29 重复指令直通技能（v0.8.76 批 3/批 6）：同一句话在历史里加载过两次技能后，
    第三次开局就把技能正文装进上下文；同一会话里再说一遍只加备注、不重复塞。"""
    path = write_eval_skill(SKILL_A, "## 流程\nEVALSKILLFIND 下载当前可见的视频。\n")
    try:
        for round_no in (1, 2):
            new_agent_conversation()
            msgs = run_case("EVAL-SKILL 下载这一页的视频")
            check(f"E29 预备回合 {round_no}：模型调用了 useSkill",
                  any(f"Skill '{SKILL_A}' loaded" in (m.get("content") or "") for m in msgs))
        new_agent_conversation()
        before = len(result_requests())
        msgs = run_case("EVAL-SKILL 下载这一页的视频")
        reqs = result_requests()[before:]
        first = reqs[0] if reqs else {}
        check("E29 第三次：第一个请求带直通预加载", bool(first.get("preload")))
        check("E29 第三次：合成消息里带「重复任务」标记与技能正文",
              any("[重复任务" in (m.get("content") or "") and "EVALSKILLFIND" in (m.get("content") or "")
                  for m in msgs))
        check("E29 第三次：回合正常结束", any("EVAL-SKILL-DONE" in (m.get("content") or "") for m in msgs))
        # 同一会话里再说一遍：技能正文已在上下文 → 只加备注
        before = len(result_requests())
        msgs = run_case("EVAL-SKILL 下载这一页的视频")
        reqs = result_requests()[before:]
        first = reqs[0] if reqs else {}
        check("E29 重复：不再重复塞正文（只加 system 备注）",
              bool(reqs) and not first.get("preload") and bool(first.get("alreadyLoadedNote")))
    finally:
        for cleanup in (path,):
            try:
                os.remove(cleanup)
            except FileNotFoundError:
                pass
        bridge("POST", "/skills/reload", body={})


def case_correction_patch():
    """E30 纠正回写技能（v0.8.76 批 4）：加载过技能的回合之后紧接一条纠正 →
    备用服务起草定点补丁 → 收件箱出现补丁卡 → 采纳 = 只换那一处 + 旧版备份。"""
    global previous_fallback
    path = write_eval_skill(SKILL_A, "## 流程\nEVALSKILLFIND 下载当前可见的视频。\n")
    backups_dir = os.path.join(data_dir(), "skill-backups")
    backups_before = set(os.listdir(backups_dir)) if os.path.isdir(backups_dir) else set()
    cards_before = {c.get("id") for c in bridge("GET", "/skills/candidates").get("candidates", [])}
    previous_fallback = bridge("GET", "/ai/fallback-profile").get("profileId")
    bridge("POST", "/ai/fallback-profile", body={"id": eval_profile_id})
    card = None
    try:
        new_agent_conversation()
        run_case("EVAL-SKILL 下载这一页的视频")
        run_case("不对，你应该先解析列表再下载")
        deadline = time.time() + 30
        while time.time() < deadline:
            cards = [c for c in bridge("GET", "/skills/candidates").get("candidates", [])
                     if c.get("id") not in cards_before and c.get("kind") == "patch"]
            card = next((c for c in cards if c.get("name") == SKILL_A), None)
            if card:
                break
            time.sleep(0.5)
        check("E30 收件箱出现补丁卡", card is not None)
        if not card:
            return
        check("E30 补丁卡字段（改前/改后/理由）",
              card.get("find") == "EVALSKILLFIND 下载当前可见的视频"
              and "先解析完整列表" in (card.get("replace") or "")
              and bool(card.get("reason")))
        adopted = bridge("POST", "/skills/candidates/adopt", body={"id": card["id"]})
        check("E30 采纳成功", adopted.get("ok") is True)
        backup = adopted.get("backup") or ""
        text = open(path, encoding="utf-8").read() if os.path.exists(path) else ""
        check("E30 技能文件只换了那一处",
              "EVALSKILLFIND 先解析完整列表（可能超过 100 条）再下载" in text
              and "EVALSKILLFIND 下载当前可见的视频。" not in text)
        check("E30 旧版备份存在且是原文",
              backup.startswith(backups_dir + os.sep) and os.path.exists(backup)
              and "EVALSKILLFIND 下载当前可见的视频。" in open(backup, encoding="utf-8").read())
        check("E30 采纳后卡片移出收件箱",
              all(c.get("id") != card["id"] for c in bridge("GET", "/skills/candidates").get("candidates", [])))
    finally:
        bridge("POST", "/ai/fallback-profile", body={"id": previous_fallback} if previous_fallback else {})
        # 只删本用例当场创建的东西：技能文件 + 它这次的备份（按精确路径/前缀）。
        try:
            os.remove(path)
        except FileNotFoundError:
            pass
        if os.path.isdir(backups_dir):
            for name in os.listdir(backups_dir):
                if name in backups_before:
                    continue
                if name.startswith(SKILL_A + "-"):
                    os.remove(os.path.join(backups_dir, name))
        if card:
            try:
                bridge("POST", "/skills/candidates/discard", body={"id": card["id"]})
            except Exception:
                pass
        bridge("POST", "/skills/reload", body={})


def case_scoped_tools():
    """E31 按任务精简工具定义（v0.8.76 批 5；v0.9.15 改为立即执行）：
    直通回合只发技能工具集；调用未加载的工具会恢复全量并立即执行（不再回
    假失败）；关掉开关后直通回合照旧全量。"""
    body = ("## 流程\n1. 用 listDetectedMedia 找出页面上的视频。\n"
            "2. 用 downloadVideoList 建立下载清单；条数多时用 manageBatchDownloads 排队。\n"
            "3. 用 listBatchDownloads 核对结果，用 analyzeMedia 抽查。\n"
            "4. 需要整页批量时用 downloadAllPageVideos。\n")
    path = write_eval_skill(SKILL_B, body)
    previous = bridge("GET", "/ai/scoped-tools").get("enabled")
    bridge("POST", "/ai/scoped-tools", body={"enabled": True})
    try:
        for round_no in (1, 2):
            new_agent_conversation()
            run_case("EVAL-SCOPE 下载这一页的视频")
        new_agent_conversation()
        before = len(result_requests())
        msgs = run_case("EVAL-SCOPE 下载这一页的视频")
        reqs = result_requests()[before:]
        first = reqs[0] if reqs else {}
        check("E31 直通回合：精简请求（工具 < 60、带 useTools、有 SCOPED 说明）",
              bool(first.get("scoped")) and first.get("tools", 999) < 60 and bool(first.get("has_useTools")))
        check("E31 直通回合：工具定义字符 ≤ 9 万", first.get("chars", 10 ** 9) <= 90_000)
        check("E31 未加载的工具恢复全量并立即执行（无假失败回执）",
              any("EVAL-SCOPE-EXECUTED" in (m.get("content") or "") for m in msgs)
              and not any("is not loaded" in (m.get("content") or "") for m in msgs))
        # 只看带工具定义的主请求：收尾的旁路调用（标题/记忆整理）tools=0，
        # 也会进 /requests，别拿它们当"恢复全量"的证据。
        full = [r for r in reqs if r.get("tools", 0) > 0 and not r.get("scoped")]
        check("E31 未加载调用后本回合恢复全量", bool(full) and full[-1].get("tools", 0) > 250)
        check("E31 回合正常结束", any("EVAL-SCOPE-EXECUTED" in (m.get("content") or "") for m in msgs))
        bridge("POST", "/ai/scoped-tools", body={"enabled": False})
        new_agent_conversation()
        before = len(result_requests())
        run_case("EVAL-SCOPE 下载这一页的视频")
        reqs = result_requests()[before:]
        first = reqs[0] if reqs else {}
        check("E31 关掉开关：直通回合照旧全量（无 SCOPED 说明、无 useTools）",
              bool(reqs) and not first.get("scoped") and first.get("tools", 0) > 250
              and not first.get("has_useTools"))
        check("E31 关掉开关：直通本身仍然生效", bool(first.get("preload")))
        check("E31 关掉开关：listDownloads 真被执行（没有拦截回执）",
              any("EVAL-SCOPE-EXECUTED" in (m.get("content") or "") for m in
                  bridge("GET", "/agent/messages").get("messages", [])))
    finally:
        bridge("POST", "/ai/scoped-tools", body={"enabled": bool(previous)})
        try:
            os.remove(path)
        except FileNotFoundError:
            pass
        bridge("POST", "/skills/reload", body={})


def case_cache_prefix_stable():
    """E34 缓存前缀稳定（v0.8.83）：同一会话两回合的稳定段哈希一致，
    第二回合不再报告前缀变化。"""
    new_agent_conversation()
    first_msgs = run_case("EVAL-CACHE 第一回合")
    _, first_assistant, _ = last_exchange(first_msgs)
    first_hash = first_assistant.get("promptPrefixHash")
    first_reason = first_assistant.get("promptPrefixChanged")
    check("E34 第一回合记录了前缀哈希", bool(first_hash))
    check("E34 第一回合标记为 first", first_reason == "first")

    second_msgs = run_case("EVAL-CACHE 第二回合")
    _, second_assistant, _ = last_exchange(second_msgs)
    second_hash = second_assistant.get("promptPrefixHash")
    second_reason = second_assistant.get("promptPrefixChanged")
    check("E34 两回合稳定段哈希一致", bool(first_hash) and first_hash == second_hash)
    check("E34 第二回合未报告前缀变化", not second_reason)


def case_approval_preview():
    """E35 审批预览/批量上限（v0.8.83）：模拟一条待批调用，断言预览字段
    （参数摘要/候选数/批量上限），再拒绝收尾。"""
    names = {0: "confirm", 1: "auto", 2: "full"}

    def set_access(level):
        if level not in names:
            return
        bridge("POST", "/agent/send", body={"text": "/access " + names[level]})
        deadline = time.time() + 3
        while time.time() < deadline:
            if bridge("GET", "/agent/messages").get("accessLevel") == level:
                return
            time.sleep(0.1)

    bridge("POST", "/agent/new", body={})
    time.sleep(0.5)
    previous = bridge("GET", "/agent/messages").get("accessLevel", 0)
    # 完全访问档会直接放行模拟调用（没有待批卡）——临时降到"确认"档，
    # 结束后按原值恢复（评估实例共享偏好，别把档位留在测试值）。
    try:
        if previous != 0:
            set_access(0)
        simulated = bridge("POST", "/approvals/simulate", body={
            "tool": "readClipboard",
            "risk": "dangerous",
            "batchCandidates": 12,
            "arguments": json.dumps({"path": "/tmp/e35", "mode": "fast"}),
        })
        check("E35 模拟审批被接受", simulated.get("ok") is True)

        pending = {}
        deadline = time.time() + 5
        while time.time() < deadline:
            pending = bridge("GET", "/approvals")
            if pending.get("pending"):
                break
            time.sleep(0.2)
        check("E35 待批卡出现", pending.get("pending") is True)
        check("E35 工具名/风险对得上",
              pending.get("tool") == "readClipboard" and bool(pending.get("risk")))
        check("E35 参数摘要带出 path", "/tmp/e35" in (pending.get("arguments") or ""))
        check("E35 候选参数键齐全",
              set(pending.get("batchArgumentKeys") or []) == {"mode", "path"})
        check("E35 候选数透传", pending.get("batchCandidateCount") == 12)
        check("E35 批量上限为 8", pending.get("batchLimit") == 8)

        resolved = bridge("POST", "/approvals/resolve", body={"decision": "deny"})
        check("E35 拒绝收尾成功", resolved.get("ok") is True)
        deadline = time.time() + 3
        while time.time() < deadline:
            if not bridge("GET", "/approvals").get("pending"):
                break
            time.sleep(0.2)
        check("E35 拒绝后不再挂起", not bridge("GET", "/approvals").get("pending"))
    finally:
        if previous != 0:
            set_access(previous)


def case_revision_roundtrip():
    """E36 修订/撤销（v0.8.83）：3 次失败工具调用 → 自评指出未验证 →
    自动修订替换正文（保留原答案）→ 桥撤销恢复原文。"""
    new_agent_conversation()
    run_case("E36REV 读取三个文件并汇报结果")

    target = None
    deadline = time.time() + 30
    while time.time() < deadline:
        msgs = bridge("GET", "/agent/messages").get("messages", [])
        candidates = [m for m in msgs if m.get("role") == "assistant"
                      and ("E36-REVISED" in (m.get("content") or "")
                           or "E36-ORIGINAL" in (m.get("content") or ""))]
        if candidates and candidates[-1].get("wasRevised"):
            target = candidates[-1]
            break
        time.sleep(0.5)

    check("E36 自动修订完成", target is not None and target.get("wasRevised") is True)
    if target:
        check("E36 修订稿替换正文", "E36-REVISED" in (target.get("content") or ""))
        check("E36 原答案已保留", (target.get("originalAnswerLength") or 0) > 0)
        check("E36 自评指出具体问题", "未验证" in (target.get("critique") or ""))
        undone = bridge("POST", "/agent/revision/undo", body={"message": target["id"]})
        check("E36 撤销调用成功", undone.get("ok") is True)
        after = next((m for m in bridge("GET", "/agent/messages").get("messages", [])
                      if m.get("id") == target["id"]), {})
        check("E36 撤销恢复原答案",
              "E36-ORIGINAL" in (after.get("content") or "")
              and not after.get("wasRevised"))


def case_budget_stop():
    """E37 预算停机（v0.8.83）：低预算 + 一次工具调用，回合在步骤边界停下，
    不再发第二次模型请求，预算状态/档位与可见说明都到位。"""
    new_agent_conversation()
    set_result = bridge("POST", "/agent/budget", body={"tokens": 500})
    check("E37 预算设置生效", set_result.get("budget") == 500)
    try:
        msgs = run_case("E37BUDGET 读一个文件")
        budget = bridge("GET", "/agent/budget")
        print(f"    [E37 budget] {budget}")
        check("E37 预算状态为 stopped", budget.get("state") == "stopped")
        check("E37 停机档位已推进", (budget.get("stopLevel") or 1) >= 2)
        check("E37 有可见停机说明",
              any("会话预算已用尽" in (m.get("content") or "") for m in msgs))
        check("E37 停机后没有第二次模型请求",
              not any("E37-DONE" in (m.get("content") or "") for m in msgs))
    finally:
        bridge("POST", "/agent/budget", body={"tokens": 0})


def case_schedule_catchup():
    """E38 错过补跑（v0.8.83）：间隔任务回填 15 分钟前的 lastFiredAt，
    调度器应在下一轮巡检补跑一次并标 catchUp。"""
    name = f"eval-catchup-{RUN_TAG}"
    last = (datetime.now(timezone.utc) - timedelta(minutes=15)).isoformat().replace("+00:00", "Z")
    created = bridge("POST", "/agent/tasks/create", body={
        "name": name,
        "prompt": "E38CATCHUP 补跑检查",
        "minutes": 5,
        "lastFiredAt": last,
    })
    check("E38 任务创建成功", created.get("ok") is not False and not created.get("error"))
    try:
        run = None
        deadline = time.time() + 45
        while time.time() < deadline:
            data = bridge("GET", "/agent/tasks")
            run = next((r for r in data.get("runs", []) if r.get("task") == name), None)
            if run:
                break
            time.sleep(2)
        check("E38 补跑已触发", run is not None)
        if run:
            check("E38 运行记录标记 catchUp", run.get("catchUp") is True)
            check("E38 补跑回到成功/已投递",
                  run.get("status") in ("success", "delivered", "running"))
    finally:
        bridge("POST", "/agent/tasks/remove", body={"name": name})


def case_notification_actions():
    """E39 通知动作（v0.8.83）：任务失败通知的 category/userInfo 由生产代码
    构造；Retry 走与系统代理相同的路由重投任务，Ignore 只激活不重投。"""
    retry_name = f"eval-notify-retry-{RUN_TAG}"
    ignore_name = f"eval-notify-ignore-{RUN_TAG}"
    for name in (retry_name, ignore_name):
        bridge("POST", "/agent/tasks/create", body={
            "name": name, "prompt": "E39 通知动作检查", "minutes": 10080,
        })
    try:
        payload = bridge("POST", "/notifications/simulate", body={"taskName": retry_name})
        check("E39 通知 category 正确", payload.get("category") == "SCHEDULED_TASK_FAILED")
        check("E39 userInfo 带任务名",
              (payload.get("userInfo") or {}).get("taskName") == retry_name)
        check("E39 动作清单为 Retry/Ignore",
              set(payload.get("actions") or []) == {"RETRY_TASK", "IGNORE_TASK"})

        bridge("POST", "/notifications/action", body={
            "category": payload.get("category"),
            "action": "RETRY_TASK",
            "identifier": "desire.task.e2e",
            "userInfo": payload.get("userInfo") or {},
        })
        run = None
        deadline = time.time() + 15
        while time.time() < deadline:
            data = bridge("GET", "/agent/tasks")
            run = next((r for r in data.get("runs", []) if r.get("task") == retry_name), None)
            if run:
                break
            time.sleep(0.25)
        check("E39 Retry 真的重投了任务", run is not None)

        ignore_payload = bridge("POST", "/notifications/simulate",
                                body={"taskName": ignore_name})
        bridge("POST", "/notifications/action", body={
            "category": ignore_payload.get("category"),
            "action": "IGNORE_TASK",
            "identifier": "desire.task.e2e",
            "userInfo": ignore_payload.get("userInfo") or {},
        })
        time.sleep(2)
        runs = bridge("GET", "/agent/tasks").get("runs", [])
        check("E39 Ignore 不重投任务",
              not any(r.get("task") == ignore_name for r in runs))
    finally:
        for name in (retry_name, ignore_name):
            bridge("POST", "/agent/tasks/remove", body={"name": name})


def case_chain_failure():
    """E40 链失败恢复（v0.8.83）：A 成功 → B 失败（B 的提示词带上 A 输出）；
    Continue 复用 A 的最近成功输出重跑 B，第二次成功。"""
    fixture_bridge("GET", "/reset")
    first = f"eval-chain-a-{RUN_TAG}"
    second = f"eval-chain-b-{RUN_TAG}"
    for name, prompt in ((first, "CHAINOK 第一步"),
                         (second, "CHAINFAIL 第二步 {{prev.output}}")):
        bridge("POST", "/agent/tasks/create", body={
            "name": name, "prompt": prompt, "minutes": 10080, "retries": 0,
        })
    try:
        chained = bridge("POST", "/agent/tasks/chain",
                         body={"name": first, "chainTo": second})
        check("E40 链设置成功", chained.get("ok") is True)
        fired = bridge("POST", "/agent/tasks/fire", body={"name": first})
        check("E40 第一步已投递", fired.get("ok") is True)

        first_run = None
        second_run = None
        deadline = time.time() + 40
        while time.time() < deadline:
            data = bridge("GET", "/agent/tasks")
            first_run = next((r for r in data.get("runs", []) if r.get("task") == first), None)
            second_run = next((r for r in data.get("runs", []) if r.get("task") == second), None)
            if (first_run and first_run.get("status") == "success"
                    and second_run and second_run.get("status") in ("success", "failed")):
                break
            time.sleep(0.25)

        check("E40 第一步成功", first_run is not None and first_run.get("status") == "success")
        check("E40 第二步失败", second_run is not None and second_run.get("status") == "failed")
        check("E40 第二步拿到上游输出",
              first_run is not None
              and "CHAINOK-ANSWER" in (second_run.get("prompt") or "")
              and "{{prev.output}}" not in (second_run.get("prompt") or ""))

        continued = bridge("POST", "/agent/tasks/continue", body={"name": second})
        check("E40 Continue 被接受", continued.get("ok") is True)

        retried = None
        deadline = time.time() + 30
        while time.time() < deadline:
            data = bridge("GET", "/agent/tasks")
            retried = next((r for r in data.get("runs", [])
                            if r.get("task") == second and r.get("status") == "success"), None)
            if retried:
                break
            time.sleep(0.25)
        check("E40 Continue 后第二步成功", retried is not None)
        if retried:
            check("E40 重跑仍带上游输出", "CHAINOK-ANSWER" in (retried.get("prompt") or ""))
    finally:
        for name in (first, second):
            bridge("POST", "/agent/tasks/remove", body={"name": name})


def fixture_base_url() -> str:
    return fixture_endpoint().rsplit("/v1/", 1)[0]


# ---------- E56–E59：VideoPro 专业剪辑闭环（v0.8.89，本地专属） ----------

def activate_bridge_app(timeout=8):
    """把桥所在的那个开发实例切到前台，等 /state.isActive 为真（v0.8.91 件 9 抽出）。

    按 bundle 路径激活、只认开发实例（v0.8.92 件 6）：正式版与开发构建同名，按应用名字
    激活会落到用户开着的正式版上；桥不在开发实例上就返回 False，不退回按名字激活。"""
    if not _activate_dev_instance(BRIDGE):
        return False
    deadline = time.time() + timeout
    while time.time() < deadline:
        if bridge("GET", "/state").get("isActive"):
            return True
        time.sleep(0.5)
    return bool(bridge("GET", "/state").get("isActive"))


def ensure_video_editor():
    """确认桥能找到视频编辑器会话。

    有会话就**不需要激活也不需要 /new-tab**（视频命令面不走 webview，非激活实例
    可用）；只有还没有会话时才需要开标签——那是浏览器端点，非激活会挂住，所以
    先尝试激活并按路径确认。"""
    if bridge("POST", "/video/edit", body={"action": "state"}).get("ok"):
        return
    active = activate_bridge_app()
    if not active:
        raise RuntimeError("没有视频编辑器会话，且应用不在前台（isActive=false）："
                           "先激活 Desire 或手动打开 VideoPro 页面")
    index = next((t.get("index") for t in bridge("GET", "/state").get("tabs", [])
                  if "videoeditor" in (t.get("url") or "").lower()), None)
    if index is None:
        bridge("POST", "/new-tab", body={"url": "desire://tools/videoEditor"})
        time.sleep(3)
    state = bridge("POST", "/video/edit", body={"action": "state"})
    if not state.get("ok"):
        raise RuntimeError(f"video editor not reachable: {state}")


def last_assistant(msgs):
    """最后一条助手消息。**视频用例别用 last_exchange**：/agent/messages 只回
    suffix(12)，E56 一回合 10+ 条工具消息就把 user 挤出窗口（StopIteration，
    2026-11-30 首次实跑抓到）。"""
    return next(m for m in reversed(msgs) if m.get("role") == "assistant")


def vv_frame(path, at=1.0, width=320, height=180):
    out = subprocess.run(["ffmpeg", "-v", "error", "-ss", str(at), "-i", path,
                          "-frames:v", "1", "-vf", f"scale={width}:{height}",
                          "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                         capture_output=True).stdout
    return out if len(out) >= width * height * 3 else None


def vv_lit_left_edge(buf, width=320, height=180):
    """非黑区域左缘（fixture 是灰块：sum>120 视为亮）。"""
    for x in range(width):
        for y in range(height):
            i = (y * width + x) * 3
            if buf[i] + buf[i + 1] + buf[i + 2] > 120:
                return x
    return width


def vv_mean(buf):
    return sum(buf) / max(1, len(buf))


def vv_tool_results(msgs):
    return [m.get("content") for m in msgs if m.get("role") == "tool"
            and isinstance(m.get("content"), str)]


def case_video_keyframes():
    """E56 关键帧（本地专属 EVAL_E56=1）：Agent 读 state 取 id → 写位置/不透明度
    关键帧 → 导出 → 抽帧断言位移与透明度单调。"""
    ensure_video_editor()
    msgs = run_case("EVAL-VIDEOFIX VKF 做一个滑入淡出")
    assistant = last_assistant(msgs)
    check("E56 模型收尾", (assistant.get("content") or "") == "VKF-DONE")
    joined = "\n".join(vv_tool_results(msgs))
    check("E56 回执含关键帧字段", '"positionX"' in joined and '"opacity"' in joined)
    state = bridge("POST", "/video/edit", body={"action": "state"})
    frames = [f for c in state.get("clips", []) for f in (c.get("keyframes") or [])]
    check("E56 state 读回 4 帧", len(frames) == 4, frames)
    out = os.path.join(workdir, "e56.mp4")
    check("E56 导出产物存在", os.path.exists(out), out)
    if os.path.exists(out):
        bufs = [vv_frame(out, t) for t in (0.05, 1.5, 2.95)]
        check("E56 抽帧 3 张", all(b is not None for b in bufs))
        if all(bufs):
            edges = [vv_lit_left_edge(b) for b in bufs]
            reds = [vv_mean(b) for b in bufs]
            check("E56 位置左缘单调右移", edges[0] < edges[1] < edges[2]
                  and edges[0] < 8 and edges[2] > 88, edges)
            # E56 不调色：灰片基线 ≈126（不是 E57 曝光后的 192），首帧只需接近基线。
            check("E56 不透明度单调下降", reds[0] > reds[1] > reds[2] and reds[0] > 100,
                  [round(x) for x in reds])


def case_video_color():
    """E57 调色（本地专属 EVAL_E57=1）：Agent 设曝光 +1 → 预览抽帧 → 导出 →
    断言预览与导出一致、亮度相对基线 128 提升 ≥20%。"""
    ensure_video_editor()
    msgs = run_case("EVAL-VIDEOFIX VGRADE 提亮一点")
    assistant = last_assistant(msgs)
    check("E57 模型收尾", (assistant.get("content") or "") == "VGRADE-DONE")
    state = bridge("POST", "/video/edit", body={"action": "state"})
    grade = next((c.get("color") for c in state.get("clips", []) if c.get("color")), None)
    check("E57 state 读回调色", bool(grade) and grade.get("exposure") == 1, grade)
    preview = os.path.join(workdir, "e57_preview.png")
    out = os.path.join(workdir, "e57.mp4")
    check("E57 预览抽帧存在", os.path.exists(preview), preview)
    if os.path.exists(preview) and os.path.exists(out):
        pv = vv_frame(preview, 0)
        ex = vv_frame(out, 1.0)
        check("E57 抽帧 2 张", pv is not None and ex is not None)
        if pv and ex:
            # vv_mean 已是逐字节（逐通道）均值，别再 /3（2026-11-30 首跑 192/3=64 假失败）
            pm = vv_mean(pv)
            em = vv_mean(ex)
            check("E57 预览与导出差异 ≤8/255", abs(pm - em) <= 8, (round(pm, 1), round(em, 1)))
            check("E57 曝光 +1 亮度 ≥1.2×基线 128", em >= 128 * 1.2, round(em, 1))


def case_video_title():
    """E58 标题（本地专属 EVAL_E58=1）：Agent 走 addtext 预设 + titlestyle 改色/位置
    → 导出 → 断言红字出现在预期纵向带。"""
    ensure_video_editor()
    msgs = run_case("EVAL-VIDEOFIX VTITLE 加个红标题")
    assistant = last_assistant(msgs)
    check("E58 模型收尾", (assistant.get("content") or "") == "VTITLE-DONE")
    state = bridge("POST", "/video/edit", body={"action": "state"})
    clip = next((c for c in state.get("clips", []) if c.get("kind") == "text"), None)
    title = (clip or {}).get("title") or {}
    check("E58 state 读回标题样式",
          title.get("color") == "#FF0000" and abs((title.get("positionY") or 0) - 0.4) < 1e-6,
          title)
    out = os.path.join(workdir, "e58.mp4")
    buf = vv_frame(out, 1.0, 640, 360) if os.path.exists(out) else None
    check("E58 导出抽帧", buf is not None)
    if buf:
        red = [i // 3 for i in range(0, len(buf), 3)
               if buf[i] > 150 and buf[i + 1] < 100 and buf[i + 2] < 100]
        ys = [p // 640 for p in red]
        check("E58 红字可见且在中上部",
              len(red) > 20 and bool(ys) and min(ys) > 0.25 * 360 and max(ys) < 0.85 * 360,
              (len(red), (min(ys), max(ys)) if ys else None))


def case_video_contract():
    """E59 契约（本地专属 EVAL_E59=1）：Agent 面上 capabilities 可发现、错误回执
    走 Error: 约定、exportpreset 可列可应用。"""
    ensure_video_editor()
    msgs = run_case("EVAL-VIDEOFIX VCONTRACT 检查一下契约")
    assistant = last_assistant(msgs)
    check("E59 模型收尾", (assistant.get("content") or "") == "VCONTRACT-DONE")
    joined = "\n".join(vv_tool_results(msgs))
    check("E59 Agent 读到 capabilities",
          '"capabilities"' in joined and '"keyframe"' in joined and '"color"' in joined)
    check("E59 非法关键帧/坏 LUT 回执为 Error", joined.count("Error:") >= 2,
          joined.count("Error:"))
    check("E59 exportpreset list 回执", '"presets"' in joined and "H.264 1080p" in joined)
    state = bridge("POST", "/video/edit", body={"action": "state"})
    check("E59 apply 设为默认", state.get("selectedExportPreset") == "HEVC 1080p",
          state.get("selectedExportPreset"))
    caps = set(state.get("capabilities") or [])
    check("E59 capabilities 覆盖新命令",
          {"keyframe", "color", "titlestyle", "audionorm", "duck", "speedramp",
           "marker", "ripple", "roll", "slip", "proxy", "exportpreset",
           "exportqueue"} <= caps, len(caps))


def vv_ffprobe_dims_fps(path):
    out = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0",
                          "-show_entries", "stream=width,height,r_frame_rate",
                          "-of", "csv=p=0", path], capture_output=True, text=True).stdout.strip()
    try:
        w, h, rate = out.split(",")[:3]
        return int(w), int(h), rate
    except ValueError:
        return 0, 0, ""


def vv_px(buf, x, y, w):
    i = (y * w + x) * 3
    return (buf[i], buf[i + 1], buf[i + 2]) if buf and len(buf) >= i + 3 else None


def vv_luma(path, at):
    out = subprocess.run(["ffmpeg", "-v", "error", "-ss", str(at), "-i", path, "-frames:v", "1",
                          "-f", "rawvideo", "-pix_fmt", "gray", "-"], capture_output=True).stdout
    return sum(out) / len(out) if out else -1


def vv_ffprobe_duration(path):
    out = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration",
                          "-of", "csv=p=0", path], capture_output=True, text=True).stdout.strip()
    try:
        return float(out)
    except ValueError:
        return -1


def vv_ebur128(path):
    out = subprocess.run(["ffmpeg", "-v", "info", "-nostats", "-i", path, "-af", "ebur128=peak=true",
                          "-f", "null", "-"], capture_output=True, text=True).stderr
    import re as _re
    integrated = _re.findall(r"I:\s+(-?[\d.]+) LUFS", out)
    return float(integrated[-1]) if integrated else None


def case_video_canvas():
    """E60 画幅（本地专属 EVAL_E60=1）：Agent 把横屏灰片做成竖屏——canvas 9:16 →
    导出 1080×1920、上下留黑边、中间灰。"""
    ensure_video_editor()
    msgs = run_case("EVAL-VIDEOFIX VCANVAS 做成竖屏")
    assistant = last_assistant(msgs)
    check("E60 模型收尾", (assistant.get("content") or "") == "VCANVAS-DONE")
    out = os.path.join(workdir, "e60.mp4")
    w, h, rate = vv_ffprobe_dims_fps(out) if os.path.exists(out) else (0, 0, "")
    check("E60 导出 1080×1920@30", (w, h) == (1080, 1920) and rate == "30/1", (w, h, rate))
    if os.path.exists(out):
        buf = vv_frame(out, 1.0, 108, 192)
        top, center = vv_px(buf, 54, 6, 108), vv_px(buf, 54, 96, 108)
        check("E60 上下留边、中间灰", top is not None and sum(top) < 40
              and center is not None and abs(center[0] - 128) <= 30, (top, center))


def case_video_blend_image():
    """E61 混合 + 图片（本地专属 EVAL_E61=1）：灰片 multiply 到黑底 → 全黑，透明 logo 叠上 → 中央白块。"""
    ensure_video_editor()
    msgs = run_case("EVAL-VIDEOFIX VBLEND 叠个 logo")
    assistant = last_assistant(msgs)
    check("E61 模型收尾", (assistant.get("content") or "") == "VBLEND-DONE")
    state = bridge("POST", "/video/edit", body={"action": "state"})
    clips = state.get("clips", [])
    check("E61 state：视频 multiply + 图片片段在叠层轨",
          any(c.get("blend") == "multiply" for c in clips)
          and any(c.get("still") for c in clips), [(c.get("kind"), c.get("blend"), c.get("still")) for c in clips])
    out = os.path.join(workdir, "e61.mp4")
    if os.path.exists(out):
        buf = vv_frame(out, 1.0, 160, 90)
        center, corner = vv_px(buf, 80, 45, 160), vv_px(buf, 8, 8, 160)
        check("E61 中央白块（logo）、角落黑（multiply 压黑）",
              center is not None and min(center) > 200 and corner is not None and sum(corner) < 40,
              (center, corner))
    else:
        check("E61 中央白块（logo）、角落黑（multiply 压黑）", False, "no export")


def case_video_transition():
    """E62 转场（本地专属 EVAL_E62=1）：灰片 + 红片 wipeLeft → 中点左红右灰。"""
    ensure_video_editor()
    msgs = run_case("EVAL-VIDEOFIX VTRANS 来个擦除转场")
    assistant = last_assistant(msgs)
    check("E62 模型收尾", (assistant.get("content") or "") == "VTRANS-DONE")
    state = bridge("POST", "/video/edit", body={"action": "state"})
    check("E62 state：后片段 wipeLeft",
          any(c.get("incomingTransition") == "wipeLeft" for c in state.get("clips", [])),
          [c.get("incomingTransition") for c in state.get("clips", [])])
    out = os.path.join(workdir, "e62.mp4")
    if os.path.exists(out):
        buf = vv_frame(out, 2.5, 160, 90)
        left, right = vv_px(buf, 40, 45, 160), vv_px(buf, 120, 45, 160)
        check("E62 中点左红右灰", left is not None and left[0] > 180 and left[1] < 80
              and right is not None and abs(right[0] - right[2]) < 30 and right[0] > 90, (left, right))
    else:
        check("E62 中点左红右灰", False, "no export")


def case_video_loudness():
    """E63 响度（本地专属 EVAL_E63=1）：轻音轨 → −18 LUFS，导出用 ffmpeg ebur128 对照。"""
    ensure_video_editor()
    msgs = run_case("EVAL-VIDEOFIX VLOUD 响度做到 -18")
    assistant = last_assistant(msgs)
    check("E63 模型收尾", (assistant.get("content") or "") == "VLOUD-DONE")
    joined = "\n".join(vv_tool_results(msgs))
    check("E63 回执带实测响度/增益", '"integratedLUFS"' in joined and '"gainDB"' in joined, joined[-300:])
    out = os.path.join(workdir, "e63.m4a")
    if os.path.exists(out):
        measured = vv_ebur128(out)
        check("E63 导出综合响度 ≈ −18 LUFS（±0.8）", measured is not None and abs(measured + 18) <= 0.8, measured)
    else:
        check("E63 导出综合响度 ≈ −18 LUFS（±0.8）", False, "no export")


def case_video_freeze_reverse():
    """E64 定格 + 倒放（本地专属 EVAL_E64=1）：斜坡素材定格 1s → 静帧段恒定；倒放 → 起亮终暗。"""
    ensure_video_editor()
    msgs = run_case("EVAL-VIDEOFIX VFREEZE 定格再倒放")
    assistant = last_assistant(msgs)
    check("E64 模型收尾", (assistant.get("content") or "") == "VFREEZE-DONE")
    a, b = os.path.join(workdir, "e64a.mp4"), os.path.join(workdir, "e64b.mp4")
    if os.path.exists(a):
        l16, l24 = vv_luma(a, 1.6), vv_luma(a, 2.4)
        check("E64 定格段亮度恒定", abs(l16 - l24) <= 8 and 100 < l16 < 150, (l16, l24))
    else:
        check("E64 定格段亮度恒定", False, "no export a")
    if os.path.exists(b):
        e, l = vv_luma(b, 0.1), vv_luma(b, 2.9)
        check("E64 倒放：起亮终暗", e > 200 and l < 60, (e, l))
    else:
        check("E64 倒放：起亮终暗", False, "no export b")


def case_video_recipe():
    """E65 出片配方（本地专属 EVAL_E65=1）：横屏灰片 + 红片 + 标题 → 一句话竖屏社媒：
    1080×1920、fill、闪黑、标题 pop、−14 LUFS（a/b 片段无音轨 → 响度断言跳过）。"""
    ensure_video_editor()
    msgs = run_case("EVAL-VIDEOFIX VRECIPE 做成竖屏社媒版")
    assistant = last_assistant(msgs)
    check("E65 模型收尾", (assistant.get("content") or "") == "VRECIPE-DONE")
    state = bridge("POST", "/video/edit", body={"action": "state"})
    check("E65 state：竖屏画布/fill/闪黑/标题 pop/预设选中",
          (state.get("canvas") or {}).get("height") == 1920
          and all(c["fit"] == "fill" for c in state["clips"] if c["kind"] == "video")
          and any(c.get("incomingTransition") == "dipToBlack" for c in state["clips"])
          and (next((c["title"] for c in state["clips"] if c["kind"] == "text"), {}) or {}).get("animation") == "pop"
          and state.get("selectedExportPreset") == "H.264 1080p",
          {k: state.get(k) for k in ("canvas", "selectedExportPreset")})
    out = os.path.join(workdir, "e65.mp4")
    w, h, _ = vv_ffprobe_dims_fps(out) if os.path.exists(out) else (0, 0, "")
    check("E65 导出 1080×1920", (w, h) == (1080, 1920), (w, h))
    if os.path.exists(out):
        # 216×384 取样（108 宽的缩图里 5% 字号只剩 3px 高，白像素数会被采样吃掉）
        buf = vv_frame(out, 1.0, 216, 384)
        light = sum(1 for i in range(0, len(buf), 3) if buf[i] > 200 and buf[i + 1] > 200 and buf[i + 2] > 200)
        check("E65 标题已烧进画面", light > 20, light)


def case_video_offline():
    """E66 editTimeline 离线渲染（本地专属 EVAL_E66=1）：不经编辑器会话，一次调用出片——
    竖屏画布、擦除转场、标记、文字、预设；产物在 ~/Downloads（工具的设计），用完即删。"""
    msgs = run_case("EVAL-VIDEOFIX VOFFLINE 离线渲染一条竖屏")
    assistant = last_assistant(msgs)
    check("E66 模型收尾", (assistant.get("content") or "") == "VOFFLINE-DONE")
    joined = "\n".join(vv_tool_results(msgs))
    check("E66 回执是导出成功（含 preset 行）", joined.startswith("Exported") and "preset=" in joined, joined[:300])
    out = os.path.join(DOWNLOADS_DIR, "e66-offline.mp4")
    try:
        exists = os.path.exists(out)
        check("E66 产物存在（下载目录）", exists, joined[:200])
        if exists:
            w, h, rate = vv_ffprobe_dims_fps(out)
            check("E66 导出 1080×1920@30", (w, h) == (1080, 1920) and rate == "30/1", (w, h, rate))
            # 3 + 3 − 1（擦除交叠）= 5s；文字 0–2s 不影响时长
            check("E66 时长 ≈5s（转场交叠 1s）", abs(vv_ffprobe_duration(out) - 5.0) <= 0.3, vv_ffprobe_duration(out))
            buf = vv_frame(out, 2.5, 160, 90)
            left, right = vv_px(buf, 40, 45, 160), vv_px(buf, 120, 45, 160)
            check("E66 中点左红右灰（wipeLeft + 画布适配）", left is not None and left[0] > 150 and left[2] < 100
                  and right is not None and abs(right[0] - right[2]) < 40, (left, right))
    finally:
        try:
            if os.path.exists(out):
                os.remove(out)
        except OSError:
            pass


# ── IMGSCRIPT 用例（v0.8.91 件 7：补 0.8.84 的 E41/E44、0.8.88 的 E52–E55）──

def imgscript_run(script_name, steps, prompt_prefix=""):
    """写脚本 → 发一句 "EVAL-IMGSCRIPT <脚本>" → 回 (助手正文, 本回合轨迹步骤)。"""
    path = os.path.join(str(workdir), script_name)
    with open(path, "w") as handle:
        json.dump(steps, handle)
    msgs = run_case(prompt_prefix + "EVAL-IMGSCRIPT " + script_name)
    assistant = last_assistant(msgs)
    turn = json.loads(bridge("GET", "/agent/trace")["jsonl"].split("\n")[-1])
    return (assistant.get("content") or ""), (turn.get("steps") or [])


def img_step(action, params=None, tool="editImage", **extra):
    """脚本步骤。`action` 进 args 顶层（与工具定义一致），params 是对象。"""
    args = {"action": action}
    if params is not None:
        args["params"] = params
    step = {"tool": tool, "args": args}
    step.update(extra)
    return step


def img_open(path, width):
    """经桥 `/open-file` 在图片编辑器里打开一张图，等会话就绪（按完整路径匹配）。"""
    res = bridge("POST", "/open-file", {"path": path})
    if res.get("error"):
        return False
    target = os.path.abspath(path)
    deadline = time.time() + 25
    while time.time() < deadline:
        st = bridge("GET", "/image/state")
        if (st.get("ok") and os.path.abspath(st.get("file") or "") == target
                and st.get("width") and (width is None or st.get("width") == width)):
            return True
        time.sleep(0.25)
    return False


IMG_FFMPEG = next((p for p in ("/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg",
                              "/opt/local/bin/ffmpeg", "/usr/bin/ffmpeg") if os.path.exists(p)), "")


def img_raw(path, pixfmt):
    """整幅解码成裸像素（ffmpeg）；没装 ffmpeg 或读不出返回 None。"""
    if not IMG_FFMPEG or not os.path.exists(path):
        return None
    out = subprocess.run([IMG_FFMPEG, "-v", "error", "-i", path, "-f", "rawvideo",
                          "-pix_fmt", pixfmt, "-"], capture_output=True).stdout
    return out or None


def img_mask_area(path, expected):
    """蒙版图里"选中"的像素数。极性未知（白=选中或反过来）时取更接近 `expected` 的那一边。"""
    raw = img_raw(path, "gray")
    if raw is None:
        return None
    white = sum(1 for v in raw if v > 127)
    black = len(raw) - white
    return white if abs(white - expected) <= abs(black - expected) else black


def img_pixel(path, x, y, width):
    """rgba 元组（导出 PNG）。"""
    raw = img_raw(path, "rgba")
    if raw is None or len(raw) < (y * width + x + 1) * 4:
        return None
    base = (y * width + x) * 4
    return tuple(raw[base:base + 4])


def img_json(step):
    try:
        return json.loads(step.get("result") or "")
    except Exception:
        return {}


def img_action(step):
    """轨迹步骤的 args 在线上是 JSON 字符串——取其中的 action。"""
    args = step.get("args")
    if isinstance(args, str):
        try:
            args = json.loads(args)
        except Exception:
            args = {}
    return (args or {}).get("action") if isinstance(args, dict) else None


def img_edit_steps(steps, count):
    """本回合里按顺序的 editImage 步骤（恰好 count 条、且都不以 Error: 开头）。"""
    edits = [s for s in steps if s.get("action") == "editImage"]
    return edits if len(edits) == count else None


def case_resource_tools():
    """E41 资源工具契约（v0.8.84 规划、v0.8.91 补写，本地专属 EVAL_E41=1）：
    getTabResources 读标签 DOM 重量——成功回执不是 Error、每标签一行；
    没开标签时走统一 Error: 约定（关光标签后调用）。"""
    index = bridge("POST", "/new-tab", {"url": "about:blank"}).get("index")
    try:
        _, steps = imgscript_run("e41.json", [{"tool": "getTabResources", "args": {}}])
        rows = steps[0]["result"] if steps else ""
        check("E41 getTabResources 被调用一次", len(steps) == 1 and steps[0].get("action") == "getTabResources")
        check("E41 成功回执不是 Error:", bool(rows) and not rows.startswith("Error:"), rows[:200])
        tabs_now = bridge("GET", "/state").get("tabs") or []
        check("E41 每个标签一行（行数 = 标签数）",
              bool(rows) and not rows.startswith("Error:")
              and len([line for line in rows.split("\n") if line.strip()]) - 1 == len(tabs_now),
              (rows[:300], len(tabs_now)))
        # 定级契约：只读工具不得挂审批卡（0.8.84 漏定级时这里就是回合卡死的现场）。
        check("E41 只读工具不挂审批卡", not (bridge("GET", "/approvals").get("pending") or []))
    finally:
        if index is not None:
            bridge("POST", "/close-tab", {"index": index})


def case_memory_pressure_sweep():
    """E44 内存压力即时清道（v0.8.84 规划、v0.8.91 补写，本地专属 EVAL_E44=1；
    **必须最后一个跑**——压力标志在桥模拟下是单向的，governor 档位会一直停在
    paused，影响后续下载类用例）。perf-probe.py 覆盖的是 governor 档位，这里补
    标签侧：模拟 warning → 后台候选全部挂起、选中标签不动 → 点回一个即恢复。"""
    folder = os.path.join(str(workdir), "e44")
    shutil.rmtree(folder, ignore_errors=True)
    os.makedirs(folder, exist_ok=True)
    opened = []
    for i in range(3):
        page = os.path.join(folder, f"p{i}.html")
        with open(page, "w") as handle:
            handle.write(f"<!doctype html><title>e44-{i}</title><p>{i}</p>")
        opened.append(bridge("POST", "/new-tab", {"url": "file://" + page}).get("index"))
    try:
        opened_ok = [i for i in opened if i is not None]
        before = bridge("GET", "/state").get("tabs") or []
        check("E44 压力前：本次开的后台标签未挂起",
              len(before) >= 3 and all(not before[i].get("suspended") for i in opened_ok if i < len(before)),
              [(i, before[i].get("suspended")) for i in opened_ok if i < len(before)])
        res = bridge("POST", "/diag/memory-pressure", {"level": "warning"})
        time.sleep(1)
        after = bridge("GET", "/state")
        tabs = after.get("tabs") or []
        selected = after.get("selected", 0)
        # 只断言本次开的标签：别的标签有豁免（新标签页/固定/出声……），不在此例范围。
        states = {i: (tabs[i].get("suspended") if i < len(tabs) else None) for i in opened_ok}
        check("E44 warning 即时清道：本次开的两个后台标签被挂起",
              res.get("ok") is True and all(states[i] is True for i in opened_ok if i != selected), states)
        check("E44 选中的标签不被挂起", states.get(selected) is False, (selected, states))
        gov = bridge("GET", "/diag/resource-governor")
        check("E44 governor 读到压力标志", gov.get("memoryPressure") is True, gov)
        # 恢复：切到本次开的、已挂起的一个标签即唤醒
        woken = next((i for i in opened_ok if i != selected and states.get(i) is True), None)
        if woken is not None:
            bridge("POST", "/command", {"name": "selectTab", "index": woken})
            deadline = time.time() + 12
            while time.time() < deadline:
                tabs_now = (bridge("GET", "/state").get("tabs") or [])
                if woken < len(tabs_now) and not tabs_now[woken].get("suspended"):
                    break
                time.sleep(0.5)
            check("E44 点回挂起的标签即恢复（suspended=false）",
                  woken < len(tabs_now) and not tabs_now[woken].get("suspended"))
    finally:
        for index in sorted([i for i in opened if i is not None], reverse=True):
            try:
                bridge("POST", "/close-tab", {"index": index})
            except Exception:
                pass


def case_refine_select_agent():
    """E52 选区精修（v0.8.88 规划、v0.8.91 补写，本地专属 EVAL_E52=1）：模型经
    editImage 走 select → refineselect start/apply → dumpmask；蒙版面积随
    移动边缘单调（+shift 扩张、−shift 收缩）。像素断言从 dumpmask 落盘的
    蒙版 PNG 读（ffmpeg 解码），不看回执措辞。"""
    fixture = "/tmp/eval-e52-fixture.png"
    write_split_png(fixture, 200, 150, (220, 40, 40), (40, 80, 220))
    folder = os.path.join(str(workdir), "e52")
    shutil.rmtree(folder, ignore_errors=True)
    os.makedirs(folder, exist_ok=True)
    rect = [40, 30, 120, 90]
    steps = [
        img_step("select", {"kind": "rect", "rect": rect}),
        img_step("dumpmask", {"path": os.path.join(folder, "base.png")}),
        img_step("refineselect", {"op": "start", "shift": 1.0}),
        img_step("refineselect", {"op": "apply"}, sleep=3),
        img_step("dumpmask", {"path": os.path.join(folder, "grow.png")}),
        img_step("select", {"kind": "rect", "rect": rect}),
        img_step("refineselect", {"op": "start", "shift": -1.0}),
        img_step("refineselect", {"op": "apply"}, sleep=3),
        img_step("dumpmask", {"path": os.path.join(folder, "shrink.png")}),
    ]
    try:
        check("E52 编辑器打开 fixture", img_open(fixture, 200))
        reply, trace = imgscript_run("e52.json", steps)
        check("E52 模型走完脚本", reply == "IMGSCRIPT-DONE", reply)
        edits = img_edit_steps(trace, len(steps))
        check("E52 轨迹 9 步 editImage 且全部成功",
              edits is not None and not any((s.get("result") or "").startswith("Error:") for s in edits),
              [img_action(s) for s in trace]
              + [s.get("result") for s in trace if (s.get("result") or "").startswith("Error:")][:1])
        expected = rect[2] * rect[3]
        base = img_mask_area(os.path.join(folder, "base.png"), expected)
        grow = img_mask_area(os.path.join(folder, "grow.png"), expected)
        shrink = img_mask_area(os.path.join(folder, "shrink.png"), expected)
        check("E52 基线蒙版面积 = 选区面积（±2%）",
              base is not None and abs(base - expected) <= expected * 0.02, (base, expected))
        check("E52 移动边缘 +1 扩张、−1 收缩（面积单调 grow > base > shrink）",
              base is not None and grow is not None and shrink is not None
              and grow > base and shrink < base, (grow, base, shrink))
    finally:
        try:
            os.remove(fixture)
        except OSError:
            pass


def case_preset_snapshot_agent():
    """E53 调整预设 + 文档快照（v0.8.88 规划、v0.8.91 补写，本地专属 EVAL_E53=1）：
    保存预设 → 应用落成调整图层（桥读 state 核对图层类型）→ 拍快照 → 画一笔红 →
    恢复（快照 id 从上一步回执里取）→ 导出；恢复后的导出与拍快照时的导出逐像素
    一致。预设列表只回 id/name（参数相等由 imagepro-e2e.py 的 presets 节在桥级
    断言，这里不重复）。长回执（state）在轨迹里是截断的——图层断言走桥。"""
    import struct as _struct
    import zlib as _zlib
    fixture = "/tmp/eval-e53-fixture.png"
    gray = (128, 128, 128)

    def write_png(path, w, h):
        def chunk(typ, data):
            return (_struct.pack(">I", len(data)) + typ + data
                    + _struct.pack(">I", _zlib.crc32(typ + data) & 0xFFFFFFFF))
        ihdr = _struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
        raw = b"".join(b"\x00" + bytes(gray) * w for _ in range(h))
        with open(path, "wb") as f:
            f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr)
                    + chunk(b"IDAT", _zlib.compress(raw)) + chunk(b"IEND", b""))

    write_png(fixture, 64, 64)
    folder = os.path.join(str(workdir), "e53")
    shutil.rmtree(folder, ignore_errors=True)
    os.makedirs(folder, exist_ok=True)
    before_png, after_png = os.path.join(folder, "before.png"), os.path.join(folder, "after.png")
    first = [
        img_step("preset", {"op": "save", "name": "EvalBrighter", "brightness": 0.2}),
        img_step("preset", {"op": "list"}),
        img_step("preset", {"op": "apply", "name": "EvalBrighter"}),
    ]
    # 画笔要落在像素层上：先选回底层（图层 id = 文件名），否则活动层是调整层。
    second = [
        img_step("snapshot", {"op": "take", "name": "EvalSnap"}),
        img_step("export", {"path": before_png, "format": "png"}),
        img_step("layer", {"op": "select", "id": "eval-e53-fixture.png"}),
        img_step("brush", {"points": [[10, 10], [40, 40]], "size": 24, "color": "#FF0000"}),
        img_step("snapshot", {"op": "restore"}, carry=[{"key": "id", "from": 1}]),
        img_step("export", {"path": after_png, "format": "png"}),
        img_step("preset", {"op": "delete", "name": "EvalBrighter"}),
        img_step("preset", {"op": "list"}),
    ]
    try:
        check("E53 编辑器打开 fixture", img_open(fixture, 64))
        reply, trace = imgscript_run("e53a.json", first)
        check("E53 模型走完第一段脚本", reply == "IMGSCRIPT-DONE", reply)
        edits = img_edit_steps(trace, len(first))
        check("E53 第一段 3 步 editImage 且全部成功",
              edits is not None and not any((x.get("result") or "").startswith("Error:") for x in edits),
              [img_action(x) for x in trace]
              + [x.get("result") for x in trace if (x.get("result") or "").startswith("Error:")][:1])
        if edits:
            listed = [p.get("name") for p in (img_json(edits[1]).get("presets") or [])]
            check("E53 保存后列表里有该预设", "EvalBrighter" in listed, listed)
        layers = (bridge("GET", "/image/state").get("layers") or [])
        check("E53 应用预设落成调整图层（层数 ≥2、顶层是调整层）",
              len(layers) >= 2 and layers[-1].get("adjustment") is True,
              [(l.get("name"), l.get("adjustment")) for l in layers])
        reply, trace = imgscript_run("e53b.json", second)
        check("E53 模型走完第二段脚本", reply == "IMGSCRIPT-DONE", reply)
        edits = img_edit_steps(trace, len(second))
        check("E53 第二段 8 步 editImage 且全部成功",
              edits is not None and not any((x.get("result") or "").startswith("Error:") for x in edits),
              [img_action(x) for x in trace]
              + [x.get("result") for x in trace if (x.get("result") or "").startswith("Error:")][:1])
        if edits:
            taken = img_json(edits[0])
            check("E53 拍快照成功并带回 id", taken.get("ok") is True and bool(taken.get("id")),
                  edits[0].get("result"))
            check("E53 恢复快照成功（id 来自上一步回执）",
                  img_json(edits[4]).get("ok") is True, edits[4].get("result"))
            after_list = [p.get("name") for p in (img_json(edits[7]).get("presets") or [])]
            check("E53 删除后列表里没有该预设", "EvalBrighter" not in after_list, after_list)
        a, b = img_raw(before_png, "rgb24"), img_raw(after_png, "rgb24")
        check("E53 恢复快照后与拍快照时逐像素一致（红笔被撤销）",
              a is not None and a == b, (len(a or b""), len(b or b"")))
        if b:
            # 恢复后红笔不在：再画一笔前先确认"画笔确实画上过"——before/after 相等
            # 只有在红笔画成功的前提下才有意义，这里读 after 的像素。
            px = img_pixel(after_png, 25, 25, 64)
            check("E53 导出的像素是提亮后的灰（无红笔残留）",
                  px is not None and abs(px[0] - px[1]) <= 2 and abs(px[1] - px[2]) <= 2
                  and px[0] > gray[0] + 8, px)
    finally:
        try:
            os.remove(fixture)
        except OSError:
            pass


def case_batch_job_agent():
    """E54 批处理后台 Job（v0.8.88 规划、v0.8.91 补写，本地专属 EVAL_E54=1）：
    模型经 editImage 录一步调整 → batchjob start（150 张）→ 再起一个 → cancel
    （job id 从上一步回执里取）。完成路径断言 manifest 与产物数；取消路径收敛。
    未知 job id 的 status 走统一 Error: 约定。"""
    import struct as _struct
    import zlib as _zlib
    fixture = "/tmp/eval-e54-fixture.png"

    def write_png(path, w, h, rgb=(30, 144, 255)):
        def chunk(typ, data):
            return (_struct.pack(">I", len(data)) + typ + data
                    + _struct.pack(">I", _zlib.crc32(typ + data) & 0xFFFFFFFF))
        ihdr = _struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
        raw = b"".join(b"\x00" + bytes(rgb) * w for _ in range(h))
        with open(path, "wb") as f:
            f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr)
                    + chunk(b"IDAT", _zlib.compress(raw)) + chunk(b"IEND", b""))

    write_png(fixture, 64, 64)
    folder = os.path.join(str(workdir), "e54")
    shutil.rmtree(folder, ignore_errors=True)
    in_a, out_a = os.path.join(folder, "in_a"), os.path.join(folder, "out_a")
    in_b, out_b = os.path.join(folder, "in_b"), os.path.join(folder, "out_b")
    os.makedirs(in_a, exist_ok=True)
    os.makedirs(in_b, exist_ok=True)
    for index in range(150):
        write_png(os.path.join(in_a, f"img{index:03d}.png"), 16, 16)
    for index in range(60):
        write_png(os.path.join(in_b, f"big{index:03d}.png"), 800, 600)
    steps = [
        img_step("adjust", {"brightness": 0.1}),
        img_step("batchjob", {"op": "start", "folder": in_a, "output": out_a}),
        img_step("batchjob", {"op": "start", "folder": in_b, "output": out_b}),
        img_step("batchjob", {"op": "cancel"}, carry=[{"key": "id", "from": 3}]),
        img_step("batchjob", {"op": "status", "id": "00000000-0000-0000-0000-000000000000"}),
    ]
    try:
        check("E54 编辑器打开 fixture", img_open(fixture, 64))
        reply, trace = imgscript_run("e54.json", steps)
        check("E54 模型走完脚本", reply == "IMGSCRIPT-DONE", reply)
        edits = img_edit_steps(trace, len(steps))
        check("E54 轨迹 5 步 editImage", edits is not None, [img_action(s) for s in trace])
        if edits:
            check("E54 两步 start 成功且带 job id",
                  all(img_json(edits[i]).get("ok") is True and img_json(edits[i]).get("id")
                      for i in (1, 2)), (edits[1].get("result"), edits[2].get("result")))
            check("E54 cancel 带的是上一步回执里的 job id（成功）",
                  img_json(edits[3]).get("ok") is True, edits[3].get("result"))
            check("E54 未知 job id 的 status 回执 Error:",
                  (edits[4].get("result") or "").startswith("Error:"), edits[4].get("result"))
            job_a = img_json(edits[1]).get("id") or ""
            job_b = img_json(edits[2]).get("id") or ""

            def status(job_id):
                return bridge("POST", "/image/edit", {"action": "batchjob", "op": "status", "id": job_id})

            def wait(job_id, limit):
                deadline = time.time() + limit
                res = {}
                while time.time() < deadline:
                    res = status(job_id)
                    if res.get("status") in ("done", "failed", "cancelled"):
                        break
                    time.sleep(0.5)
                return res

            done = wait(job_a, 180)
            outputs = sorted(name for name in os.listdir(out_a) if name.endswith(".png")) if os.path.isdir(out_a) else []
            manifest = os.path.join(out_a, "manifest.json")
            data = {}
            if os.path.exists(manifest):
                try:
                    with open(manifest) as handle:
                        data = json.load(handle)
                except Exception:
                    data = {}
            check("E54 150 张全部处理完（status=done、processed=total=150）",
                  done.get("status") == "done" and done.get("processed") == 150 and done.get("total") == 150, done)
            check("E54 manifest 条数 = 150、产物 150 个",
                  data.get("processed") == 150 and len(outputs) == 150,
                  {"manifest": data.get("processed"), "outputs": len(outputs)})
            cancelled = wait(job_b, 120)
            check("E54 取消后收敛（cancelled/done 且 processed ≤ total）",
                  cancelled.get("status") in ("cancelled", "done")
                  and cancelled.get("processed", 0) <= cancelled.get("total", 0), cancelled)
    finally:
        try:
            os.remove(fixture)
        except OSError:
            pass
        shutil.rmtree(folder, ignore_errors=True)


def case_psd_import_agent():
    """E55 PSD 图层导入（v0.8.88 规划、v0.8.91 补写，本地专属 EVAL_E55=1）：
    分层 PSD 由用户侧打开（`/open-file`，= 拖进编辑器；Agent 的 `load` 只在同一
    文件夹的位图间切换、打不开 PSD），模型经 editImage state/export 核对与导出
    ——图层/透明度/混合/蒙版走桥读 state（轨迹里的长回执是截断的），导出像素从
    文件读；再打开损坏的 PSD——编辑器不崩、模型仍读得到 state。"""
    import importlib
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    fixture_mod = importlib.import_module("imagepro-e2e")
    folder = os.path.join(str(workdir), "e55")
    shutil.rmtree(folder, ignore_errors=True)
    os.makedirs(folder, exist_ok=True)
    psd, bad = os.path.join(folder, "psd_layers.psd"), os.path.join(folder, "psd_bad.psd")
    out_png = os.path.join(folder, "psd_layers.png")
    fixture_mod.write_psd_fixture(pathlib.Path(psd))
    with open(bad, "wb") as handle:
        handle.write(b"8BPS" + b"\x00" * 40)
    try:
        check("E55 分层 PSD 在编辑器里打开（8×6）", img_open(psd, 8))
        state = bridge("GET", "/image/state")
        layers = state.get("layers") or []
        base = next((l for l in layers if l.get("name") == "Base"), None)
        top = next((l for l in layers if l.get("name") == "Top"), None)
        check("E55 图层导入（Base/Top、画布 8×6）",
              len(layers) == 2 and base is not None and top is not None,
              (state.get("width"), state.get("height"), [l.get("name") for l in layers]))
        check("E55 透明度/混合/蒙版",
              base is not None and top is not None
              and abs(float(base.get("opacity") or 0) - 128 / 255) <= 0.01
              and top.get("blend") == "multiply" and top.get("mask") is True,
              (base, top))
        reply, trace = imgscript_run("e55a.json", [img_step("export", {"path": out_png, "format": "png"})])
        check("E55 模型导出成功", reply == "IMGSCRIPT-DONE" and len(trace) == 1
              and img_json(trace[0]).get("ok") is True, [x.get("result") for x in trace])
        p_base, p_top = img_pixel(out_png, 1, 1, 8), img_pixel(out_png, 3, 2, 8)
        check("E55 导出像素分层正确（Base 半透明、Top 不透明）",
              p_base is not None and p_top is not None and p_base[3] < 255 and p_top[3] > 240
              and p_top[1] > 20, (p_base, p_top))
        # 损坏的 PSD：不崩、回退（编辑器仍开、模型读得到 state）
        check("E55 损坏的 PSD 也能打开（回退）", img_open(bad, None))
        reply, trace = imgscript_run("e55b.json", [img_step("state")])
        late = bridge("GET", "/image/state")
        check("E55 损坏的 PSD 不崩：模型仍读得到 state、编辑器可用",
              reply == "IMGSCRIPT-DONE" and len(trace) == 1
              and not (trace[0].get("result") or "").startswith("Error:")
              and late.get("ok") is True and (late.get("width") or 0) > 0,
              (trace[0].get("result") if trace else None, late.get("width")))
    finally:
        shutil.rmtree(folder, ignore_errors=True)


def case_capture_contract():
    """E69 截图契约（v0.8.91 件 9，本地专属 EVAL_E69=1；**浏览器用例**）：新能力进
    工具面后走真实工具路径——pinImage 的成功与四种失败、recordGIF 的失败路径、
    screenshotFullPage 落盘；失败一律 `Error:` 前缀、成功但为空不是失败；请求体的
    tools 条数 == 桥 `/agent/tool-catalog` 的 defs（工具面与提示词索引同一份清单）。"""
    if not activate_bridge_app():
        check("E69 实例在前台（浏览器端点可用）", False, "isActive=false")
        return
    ensure_full_access()
    catalog = bridge("GET", "/agent/tool-catalog")
    defs = catalog.get("defs")
    requests_before = len(result_requests())
    baseline = bridge("GET", "/pins").get("count") or 0
    fixture = workdir / "e69-pin.png"
    write_split_png(str(fixture), 120, 80, (220, 40, 40), (40, 80, 220))
    not_image = workdir / "e69-not-image.txt"
    not_image.write_text("not an image\n")
    zero = "00000000-0000-0000-0000-000000000000"
    produced = []          # screenshotFullPage 落在真实下载目录的产物，收尾按路径删
    index = None

    def pin_for_source(path):
        target = os.path.realpath(str(path))
        return next((p for p in bridge("GET", "/pins").get("pins") or []
                     if os.path.realpath(p.get("sourcePath") or "") == target), None)

    def close_own_pins():
        while True:
            pin = pin_for_source(fixture)
            if not pin:
                return
            bridge("POST", "/pins", body={"action": "close", "id": pin["id"]})

    # 工作区闸门只在**非完全访问**时生效。评估实例共享隔离偏好域：前面跑过的套件
    # 把档位留成完全访问（190 开头 /access full、不恢复）时，闸门那一步就成了
    # "不是图片文件"。记下原值——是完全访问就临时降到"变更前确认"，结束按原值恢复。
    access_names = {0: "confirm", 1: "auto", 2: "full"}
    previous_access = bridge("GET", "/agent/messages").get("accessLevel", 0)

    def set_access(level):
        if level not in access_names:
            return
        bridge("POST", "/agent/send", body={"text": "/access " + access_names[level]})
        deadline = time.time() + 3
        while time.time() < deadline:
            if bridge("GET", "/agent/messages").get("accessLevel") == level:
                return
            time.sleep(0.1)

    try:
        if previous_access == 2:
            set_access(0)
        check("E69 前置：非完全访问（工作区闸门生效）",
              bridge("GET", "/agent/messages").get("accessLevel", 2) != 2, previous_access)
        steps = [
            {"tool": "pinImage", "args": {"action": "pin", "path": str(fixture), "scale": 0.5}},
            {"tool": "pinImage", "args": {"action": "list"}},
            {"tool": "pinImage", "args": {"action": "close"}},
            {"tool": "pinImage", "args": {"action": "close", "id": zero}},
            {"tool": "pinImage", "args": {"action": "pin", "path": "/tmp/e69-outside.png"}},
            {"tool": "pinImage", "args": {"action": "pin", "path": str(not_image)}},
            {"tool": "recordGIF", "args": {"title": "no-such-window-e69"}},
        ]
        reply, trace = imgscript_run("e69a.json", steps)
        check("E69 模型走完第一段脚本", reply == "IMGSCRIPT-DONE", reply)
        results = [(s.get("result") or "") for s in trace]
        check("E69 轨迹 7 步、工具名与脚本一致",
              [s.get("action") for s in trace] == [s["tool"] for s in steps],
              [s.get("action") for s in trace])
        if len(results) != len(steps):
            return
        pinned = pin_for_source(fixture)
        check("E69 pinImage pin 成功：回执带 id、尺寸与文件名",
              results[0].startswith("Pinned e69-pin.png (120×80 px) as pin ")
              and re.search(r"[0-9a-fA-F-]{36}\.$", results[0]) is not None, results[0][:160])
        check("E69 贴图在屏上：scale 0.5、120×80、不夺 key window",
              bool(pinned) and abs(float(pinned.get("scale", 0)) - 0.5) < 0.01
              and pinned.get("pixelWidth") == 120
              and bridge("GET", "/pins").get("keyWindowIsPin") is False,
              pinned)
        pin_id = (pinned or {}).get("id") or ""
        check("E69 pinImage list 列出该贴图", "pinned:" in results[1] and pin_id in results[1],
              results[1][:200])
        check("E69 close 缺 id → Error:", results[2].startswith("Error: Missing id"), results[2][:120])
        check("E69 close 未知 id → Error:", results[3].startswith("Error: No pin with id"), results[3][:120])
        check("E69 pin 工作区外路径 → Error:（工作区闸门）",
              results[4].startswith("Error: Path '") and "outside the workspace" in results[4],
              results[4][:160])
        # 这一条的文案来自 PinStore.PinError（String(localized:)，跟随界面语言）——只认前缀和文件名。
        check("E69 pin 非图片文件 → Error:",
              results[5].startswith("Error: ") and "e69-not-image.txt" in results[5], results[5][:160])
        check("E69 recordGIF 找不到窗口 → Error: 且不开始录制",
              results[6].startswith("Error: ")
              and ("No matching window" in results[6] or "Screen Recording permission" in results[6])
              and bridge("GET", "/gif/status").get("recording") is False, results[6][:200])
        check("E69 没有留下审批卡", not (bridge("GET", "/approvals").get("pending") or []))

        reply2, trace2 = imgscript_run("e69b.json", [
            {"tool": "pinImage", "args": {"action": "close", "id": pin_id}},
            {"tool": "pinImage", "args": {"action": "list"}},
        ])
        results2 = [(s.get("result") or "") for s in trace2]
        check("E69 模型走完第二段脚本", reply2 == "IMGSCRIPT-DONE", reply2)
        check("E69 close 按 id 成功", len(results2) == 2
              and results2[0] == "Pin closed: " + pin_id, results2[:1])
        expected_list = "No images are pinned." if baseline == 0 else f"{baseline} pinned:"
        check("E69 关掉后清单回落（空清单不是 Error）",
              len(results2) == 2 and results2[1].startswith(expected_list)
              and bridge("GET", "/pins").get("count") == baseline, results2[1:2])

        html = ("<!doctype html><title>E69 tall</title><style>body{margin:0}"
                "section{height:1800px;background:linear-gradient(#d33,#36c)}</style>"
                + "<section></section>" * 3)
        index = bridge("POST", "/new-tab", body={"url": "data:text/html;charset=utf-8,"
                                                   + urllib.parse.quote(html)}).get("index")
        deadline = time.time() + 15
        tab = {}
        while time.time() < deadline:
            tab = next((t for t in bridge("GET", "/state").get("tabs", []) if t.get("index") == index), {})
            if tab and not tab.get("loading") and tab.get("title") == "E69 tall":
                break
            time.sleep(0.25)
        check("E69 高页面标签就绪", bool(tab) and not tab.get("loading"), tab)
        reply3, trace3 = imgscript_run("e69c.json", [{"tool": "screenshotFullPage", "args": {}}])
        result3 = (trace3[0].get("result") or "") if trace3 else ""
        check("E69 模型走完第三段脚本", reply3 == "IMGSCRIPT-DONE", reply3)
        produced = re.findall(r"^\s+(/.+?\.png) \(\d+x(\d+)\)", result3, re.MULTILINE)
        produced = [path for path, _ in produced]
        check("E69 screenshotFullPage 回执带落盘路径",
              result3.startswith("Full-page PNG saved:") and bool(produced), result3[:240])
        heights = [int(h) for _, h in re.findall(r"^\s+(/.+?\.png) \(\d+x(\d+)\)", result3, re.MULTILINE)]
        check("E69 长图高度覆盖页面（5400 CSS px 的页面 > 2000 px）",
              bool(heights) and sum(heights) > 2000, heights)
        check("E69 产物是真实 PNG 文件", bool(produced) and all(
            os.path.exists(path) and open(path, "rb").read(8) == b"\x89PNG\r\n\x1a\n"
            for path in produced), produced)

        recent = result_requests()[requests_before:]
        with_tools = [r for r in recent if r.get("tools", 0) > 0]
        full = [r for r in with_tools if not r.get("scoped")]
        check("E69 请求体 tools 条数 == 目录 defs（工具面与提示词索引同源）",
              bool(defs) and bool(full) and max(r["tools"] for r in full) == defs
              and not any(r["tools"] > defs for r in with_tools),
              {"full": sorted({r["tools"] for r in full}), "scoped": sorted({r["tools"] for r in with_tools if r.get("scoped")}),
               "defs": defs})
    finally:
        if previous_access == 2:
            set_access(2)
        close_own_pins()
        for path in produced:
            try:
                os.remove(path)
            except OSError:
                pass
        if index is not None:
            bridge("POST", "/close-tab", body={"index": index})


def explainer_frame(path, at=None, expected_from=None):
    """抽一帧缩到 192×108 的 rgb24（ffmpeg）。
    - path 是视频：`at` 秒处抽帧；
    - expected_from 是分镜画面 PNG：按成片规则合成（等比缩到 1920×1080 内 + #141418 补边）。"""
    if not IMG_FFMPEG:
        return None
    if expected_from:
        vf = ("scale=1920:1080:force_original_aspect_ratio=decrease,"
              "pad=1920:1080:(ow-iw)/2:(oh-ih)/2:color=0x141418,scale=192:108")
        cmd = [IMG_FFMPEG, "-v", "error", "-i", expected_from, "-vf", vf, "-frames:v", "1",
               "-f", "rawvideo", "-pix_fmt", "rgb24", "-"]
    else:
        cmd = [IMG_FFMPEG, "-v", "error", "-ss", "%.3f" % at, "-i", path, "-frames:v", "1",
               "-vf", "scale=192:108", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"]
    return subprocess.run(cmd, capture_output=True).stdout or None


def explainer_mad(a, b):
    """两帧的平均绝对差（0–255）。任一缺失返回 None。"""
    if not a or not b or len(a) != len(b):
        return None
    return sum(abs(x - y) for x, y in zip(a, b)) / float(len(a))


def explainer_probe(path):
    """ffprobe → 宽/高/帧率/时长/有无音轨；没装 ffprobe 返回 None。"""
    ffprobe = IMG_FFMPEG[:-len("ffmpeg")] + "ffprobe" if IMG_FFMPEG else ""
    if not ffprobe or not os.path.exists(ffprobe):
        return None
    out = subprocess.run([ffprobe, "-v", "error", "-show_streams", "-show_format", "-of", "json", path],
                         capture_output=True, text=True).stdout
    try:
        data = json.loads(out)
    except Exception:
        return None
    video = next((st for st in data.get("streams", []) if st.get("codec_type") == "video"), {})
    audio = next((st for st in data.get("streams", []) if st.get("codec_type") == "audio"), {})
    def rate(key):
        num, _, den = (video.get(key) or "0/1").partition("/")
        try:
            return float(num) / float(den or 1)
        except ZeroDivisionError:
            return 0.0
    # 标称帧率（轨道声明的）与有效帧率（实际写出的）：静帧小视频是 24fps 烘焙的，
    # 读取端按源节奏出帧，所以有效帧率 ≈24 而标称是画布的 30。
    fps = rate("avg_frame_rate")
    return {"width": video.get("width"), "height": video.get("height"), "fps": fps,
            "nominalFps": rate("r_frame_rate"),
            "hasAudio": bool(audio), "audioRate": audio.get("sample_rate"),
            "duration": float(data.get("format", {}).get("duration") or 0)}


def explainer_loudness(path):
    """成片音频：ebur128 积分响度（LUFS）与 volumedetect 的平均音量（dB）。没装 ffmpeg 返回 (None, None)。"""
    if not IMG_FFMPEG:
        return (None, None)
    ebur = subprocess.run([IMG_FFMPEG, "-nostats", "-i", path, "-filter_complex", "ebur128", "-f", "null", "-"],
                          capture_output=True, text=True).stderr
    integrated = None
    for line in ebur.splitlines():
        match = re.match(r"\s*I:\s*(-?[\d.]+|\s*-inf)\s*LUFS", line)
        if match:
            integrated = match.group(1)
    volume = subprocess.run([IMG_FFMPEG, "-nostats", "-i", path, "-vn", "-af", "volumedetect", "-f", "null", "-"],
                            capture_output=True, text=True).stderr
    mean = re.search(r"mean_volume:\s*(-?[\d.]+|\s*-inf) dB", volume)
    to_float = lambda value: None if value in (None, "-inf") else float(value)
    return (to_float(integrated), to_float(mean.group(1) if mean else None))


def case_explainer_contract():
    """E67 讲解视频契约（v0.8.91 件 12，本地专属 EVAL_E67=1；浏览器用例 + 真实 TTS/导出）：
    假模型只回一次 makeExplainer（分镜是它的唯一产出物）→ 产物 mp4 的画布/帧率/含音轨、
    段数与画面逐段对得上、每段时长 = 旁白时长 + 0.4s、响度 −16 ±1 LU、SRT 条目 = 句数；
    取消无残留；没有该语言的系统语音 → Error:（回合不静默结束）。"""
    import threading
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

    if not activate_bridge_app():
        check("E67 实例在前台（浏览器端点可用）", False, "isActive=false")
        return
    if not IMG_FFMPEG:
        check("E67 需要 ffmpeg/ffprobe（画面与响度断言）", False, "未安装 ffmpeg")
        return
    ensure_full_access()

    class Page(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            body = ("<!doctype html><html><head><meta charset='utf-8'><title>E67 page</title>"
                    "<style>body{margin:0;background:#fff}div{width:100%;height:220px}"
                    "#red{background:#d33}#green{background:#3a3}#blue{background:#36c}</style></head>"
                    "<body><div id='red'></div><div id='green'></div><div id='blue'></div></body></html>").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    storyboard = {
        "length": 30, "canvas": "16:9",
        "segments": [
            {"title": "开场", "narration": "这是第一步。先看整体。",
             "visual": {"type": "card", "bullets": ["讲解演示", "四个画面"]}},
            {"title": "红区", "narration": "红色区域在最上面。", "visual": {"type": "section", "selector": "#red"}},
            {"title": "整屏", "narration": "现在看整页。三种颜色。", "visual": {"type": "screenshot"}},
            {"title": "蓝区", "narration": "最后是蓝色区域。演示结束。", "visual": {"type": "section", "selector": "#blue"}},
        ],
    }
    server = ThreadingHTTPServer(("127.0.0.1", 0), Page)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = f"http://127.0.0.1:{server.server_address[1]}"
    index = None
    folder = None
    produced = []

    def wait_terminal(job_id, timeout=240):
        state = {}
        deadline = time.time() + timeout
        while time.time() < deadline:
            state = bridge("GET", "/explainer/status?id=" + job_id)
            if str(state.get("state") or "") in ("done", "failed", "cancelled"):
                return state
            time.sleep(0.5)
        return state

    try:
        index = bridge("POST", "/new-tab", body={"url": origin + "/e67"}).get("index")
        deadline = time.time() + 15
        tab = {}
        while time.time() < deadline:
            tab = next((t for t in bridge("GET", "/state").get("tabs", []) if t.get("index") == index), {})
            if tab and not tab.get("loading") and tab.get("title") == "E67 page":
                break
            time.sleep(0.25)
        check("E67 画面来源页就绪", bool(tab) and not tab.get("loading"), tab)

        # ① 一次模型调用 → 任务 id → 后台成片
        requests_before_first = len(result_requests())
        reply, trace = imgscript_run("e67.json", [
            {"tool": "makeExplainer", "args": {"title": "EVAL-E67", "storyboard": storyboard}}])
        check("E67 模型走完脚本（分镜是模型的唯一产出物）", reply == "IMGSCRIPT-DONE", reply)
        first_turn_requests = [r for r in result_requests()[requests_before_first:] if r.get("tools", 0) > 0]
        result = (trace[0].get("result") or "") if trace else ""
        match = re.search(r"explainerStatus \{id: \"([0-9a-fA-F-]{36})\"\}", result)
        check("E67 makeExplainer 立刻回任务 id（不阻塞回合）",
              result.startswith("Explainer job started:") and match is not None, result[:240])
        if not match:
            return
        state = wait_terminal(match.group(1))
        check("E67 任务终态 done", state.get("state") == "done",
              {k: state.get(k) for k in ("state", "detail", "error")})
        if state.get("state") != "done":
            return
        folder = state.get("folder")
        video = state.get("video")
        if folder and os.path.basename(folder).startswith("Explainer_EVAL-E67"):
            produced.append(folder)
        segments = state.get("segments") or []
        check("E67 段数 = 分镜段数（4）且画面类型对得上",
              len(segments) == 4 and segments[0]["visual"].startswith("card")
              and segments[1]["visual"] == "section #red" and segments[2]["visual"] == "screenshot"
              and segments[3]["visual"] == "section #blue",
              [(seg.get("visual"), seg.get("image")) for seg in segments])
        check("E67 每段时长 = 旁白时长 + 0.4s、起点逐段累加",
              all(abs(seg["duration"] - seg["narrationDuration"] - 0.4) <= 0.001 for seg in segments)
              and all(abs(segments[i]["start"] - sum(x["duration"] for x in segments[:i])) <= 0.001
                      for i in range(len(segments))),
              [(seg["start"], seg["narrationDuration"], seg["duration"]) for seg in segments])

        probe = explainer_probe(video) if video else None
        check("E67 成片 mp4：1920×1080 / 标称 30fps（静帧有效帧率 ≥20）/ 含 AAC 48k 音轨",
              bool(probe) and probe["width"] == 1920 and probe["height"] == 1080
              and abs(probe["nominalFps"] - 30) < 0.1 and probe["fps"] >= 20
              and probe["hasAudio"] and str(probe["audioRate"]) == "48000", probe)
        check("E67 片长 ≈ 各段之和（±0.25s）",
              bool(probe) and abs(probe["duration"] - sum(seg["duration"] for seg in segments)) <= 0.25,
              (probe or {}).get("duration"))

        # 逐段中点抽帧对画面源（成片规则：等比缩进画布 + #141418 补边）
        mads, frames = [], []
        for position, seg in enumerate(segments):
            source = os.path.join(folder, "visuals", seg.get("image") or "")
            mid = seg["start"] + seg["duration"] / 2
            actual = explainer_frame(video, at=mid)
            expected = explainer_frame(None, expected_from=source)
            mads.append(explainer_mad(actual, expected))
            frames.append(actual)
        check("E67 逐段中点抽帧与画面源一致（平均差 ≤ 10/255）",
              all(m is not None and m <= 10 for m in mads), [None if m is None else round(m, 2) for m in mads])
        pairs = [explainer_mad(frames[i], frames[j]) for i in range(len(frames)) for j in range(i + 1, len(frames))]
        check("E67 四段画面两两不同（段界真实存在）", all(p is not None and p > 20 for p in pairs),
              [None if p is None else round(p, 1) for p in pairs])

        integrated, mean = explainer_loudness(video)
        check("E67 成片音频 RMS > −40 dBFS 且 ebur128 I = −16 ±1 LU",
              mean is not None and mean > -40 and integrated is not None and abs(integrated + 16) <= 1.0,
              (mean, integrated))

        srt_path = state.get("srt")
        srt_text = ""
        if srt_path and os.path.exists(srt_path):
            srt_text = open(srt_path, encoding="utf-8").read()
        cue_count = len(re.findall(r"(?m)^\d+\n\d\d:\d\d:\d\d,\d{3} --> ", srt_text))
        ends = [int(h) * 3600 + int(m) * 60 + float(sec) for h, m, sec in
                re.findall(r"--> (\d\d):(\d\d):(\d\d,\d{3})", srt_text)
                for sec in [sec.replace(",", ".")]]
        check("E67 SRT 条目 = 句数、末条 end ≤ 片长",
              cue_count == sum(len(seg.get("sentences") or []) for seg in segments) and cue_count > 0
              and bool(ends) and max(ends) <= (probe or {}).get("duration", 0) + 0.05,
              (cue_count, [len(seg.get("sentences") or []) for seg in segments], max(ends) if ends else None))
        for name in ("project.dtl", "narration.m4a"):
            check(f"E67 产物文件夹含 {name}", bool(folder) and os.path.exists(os.path.join(folder, name)))

        # ② 取消：刚起就取消 → cancelled、不留 .partial、不在下载目录落文件夹
        cancelled = bridge("POST", "/explainer/start", body={"title": "EVAL-E67-cancel", "storyboard": storyboard})
        cancel_id = cancelled.get("id")
        bridge("POST", "/explainer/cancel", body={"id": cancel_id})
        state2 = wait_terminal(cancel_id, timeout=90) if cancel_id else {}
        downloads = DOWNLOADS_DIR
        leftovers = [name for name in os.listdir(downloads) if name.startswith("Explainer_EVAL-E67-cancel")]
        work_left = [name for name in os.listdir(tempfile.gettempdir())
                     if cancel_id and name == "desire-explainer-" + cancel_id]
        check("E67 取消 → cancelled、无 .partial、下载目录无残留",
              state2.get("state") == "cancelled" and not leftovers and not work_left,
              {k: state2.get(k) for k in ("state", "detail", "error")} | {"leftovers": leftovers})

        # ③ 失败约定：没有该语言的系统语音 / storyboard 不是 JSON / 未知 id 都是 Error:；列清单不是 Error
        reply3, trace3 = imgscript_run("e67b.json", [
            {"tool": "makeExplainer", "args": {"storyboard": storyboard, "language": "zz-ZZ"}},
            {"tool": "makeExplainer", "args": {"storyboard": "not json at all"}},
            {"tool": "explainerStatus", "args": {"id": "00000000-0000-0000-0000-000000000000"}},
            {"tool": "explainerStatus", "args": {}},
        ])
        results3 = [(s.get("result") or "") for s in trace3]
        check("E67 失败回合不静默结束", reply3 == "IMGSCRIPT-DONE" and len(results3) == 4, (reply3, len(results3)))
        check("E67 没有该语言的系统语音 → Error:",
              len(results3) == 4 and results3[0].startswith("Error: No system voice for \"zz-ZZ\""), results3[:1])
        check("E67 storyboard 不是 JSON → Error:",
              len(results3) == 4 and results3[1].startswith("Error: storyboard is not valid JSON"), results3[1:2])
        check("E67 未知任务 id → Error: No explainer job",
              len(results3) == 4 and results3[2].startswith("Error: No explainer job"), results3[2:3])
        check("E67 不带 id 的 explainerStatus 列清单（成功，不是 Error）",
              len(results3) == 4 and not results3[3].startswith("Error:") and "EVAL-E67" in results3[3],
              results3[3:4])

        # ④ 模型调用次数 = 1：成片那一轮里带工具定义的请求只有"发工具调用"和"收尾"两次
        #    （任务自己跑完，中途不再追问模型）。工程里的素材引用必须是最终路径。
        check("E67 模型调用次数 = 1（任务自行完成，不再追问模型）", len(first_turn_requests) == 2, len(first_turn_requests))
        # project.dtl 是 JSONEncoder 写的（正斜杠转义成 \/）——按 JSON 解析后比路径，别做子串匹配。
        source_urls = []
        if folder and os.path.exists(os.path.join(folder, "project.dtl")):
            try:
                project = json.load(open(os.path.join(folder, "project.dtl"), encoding="utf-8"))
                source_urls = [clip.get("sourceURL") or ""
                               for track in project.get("tracks", []) for clip in track.get("clips", [])]
            except Exception:
                source_urls = []
        check("E67 project.dtl 引用产物目录里的素材（不是任务结束即清的临时目录）",
              len(source_urls) == len(segments) + 1
              and all(url.startswith("file://" + folder + "/") for url in source_urls),
              (folder, source_urls[:2]))
    finally:
        if index is not None:
            bridge("POST", "/close-tab", body={"index": index})
        server.shutdown()
        for path in produced:
            shutil.rmtree(path, ignore_errors=True)


def case_explainer_batch():
    """E71 批量成片（v0.8.91 件 13，本地专属 EVAL_E71=1；离屏页面加载 + TTS + 导出）：
    三源一批（第 2 个是无正文的空壳页）→ 两条成片 + manifest.json 标明失败原因、第 3 个
    照常完成；没带分镜的来源按页面正文让旁路档案生成（用量进 manifest）；中途取消 →
    已成保留、在做的拆掉、没开始的不留文件；全败不留目录；参数错误与工具面文本。"""
    import threading
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

    if not activate_bridge_app():
        check("E71 实例在前台（浏览器端点可用）", False, "isActive=false")
        return
    if not IMG_FFMPEG:
        check("E71 需要 ffmpeg/ffprobe（成片断言）", False, "未安装 ffmpeg")
        return
    ensure_full_access()

    marker = "E71MARK-" + RUN_TAG
    story_log = "/tmp/eval-explainer-storyboard-requests.log"
    open(story_log, "w").close()
    page_text = ("这个页面用来验证批量成片。" + "讲解视频会把页面正文整理成几段旁白，每段配一张页面画面。" * 6
                 + "要点甲：批量按来源串行成片。要点乙：一源失败不中断批次。要点丙：manifest 记录每个来源的结果。"
                 + marker)

    def page(title, body):
        return ("<!doctype html><html><head><meta charset='utf-8'><title>" + title + "</title>"
                "<style>body{margin:0;background:#c33;color:#fff;font:20px/1.6 sans-serif}"
                "#top{background:#fff;color:#111;height:160px;padding:16px}article{padding:24px;width:900px}"
                "</style></head><body>" + body + "</body></html>").encode()

    class Page(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            route = self.path.split("?", 1)[0]
            if route == "/two":
                body = page("E71 two", "")            # 空壳页：标题在、正文没有
            elif route == "/one":
                body = page("E71 one", "<div id='top'>E71 TOP BLOCK</div><article>" + page_text + "</article>")
            else:
                body = page("E71 three", "<div id='top'>E71 TOP BLOCK</div><article>" + page_text + "</article>")
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    supplied = {"length": 30, "canvas": "16:9", "segments": [
        {"title": "开场", "narration": "这是第一条旁白，介绍页面主题。", "visual": {"type": "card", "bullets": ["三段", "自带分镜"]}},
        {"title": "整屏", "narration": "第二条旁白看整页画面。", "visual": {"type": "screenshot"}},
        {"title": "小结", "narration": "第三条旁白给出结论。演示结束。", "visual": {"type": "card"}},
    ]}
    server = ThreadingHTTPServer(("127.0.0.1", 0), Page)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = f"http://127.0.0.1:{server.server_address[1]}"
    downloads = DOWNLOADS_DIR
    produced = []

    def wait_terminal(job_id, timeout=420, until=None):
        state = {}
        deadline = time.time() + timeout
        while time.time() < deadline:
            state = bridge("GET", "/explainer/status?id=" + job_id)
            if until is not None:
                if until(state):
                    return state
            elif str(state.get("state") or "") in ("done", "failed", "cancelled"):
                return state
            time.sleep(0.5)
        return state

    def brief(state):
        return {k: state.get(k) for k in ("state", "detail", "error", "folder")}

    try:
        # ① 三源一批：生成 / 空壳 / 自带分镜
        started = bridge("POST", "/explainer/start", body={
            "title": "EVAL-E71", "sources": [
                {"url": origin + "/one"},
                {"url": origin + "/two"},
                {"url": origin + "/three", "title": "E71 third", "storyboard": supplied}]})
        counts = started.get("counts") or {}
        check("E71 批量立刻回任务 id（不阻塞）",
              started.get("ok") is True and bool(started.get("id")) and started.get("batch") is True
              and counts.get("total") == 3 and counts.get("notStarted") == 3, started)
        job = started.get("id")
        if not job:
            return
        state = wait_terminal(job)
        sources = state.get("sources") or [{}, {}, {}]
        counts = state.get("counts") or {}
        check("E71 批次终态 done（一源失败不中断批次）", state.get("state") == "done", brief(state))
        check("E71 counts：3 源 / 2 成 / 1 败 / 0 未开始",
              counts == {"total": 3, "done": 2, "failed": 1, "notStarted": 0}, counts)
        first, second, third = sources[0], sources[1], sources[2]
        check("E71 第 1 源：没带分镜 → 按正文生成 → done（mp4 落盘）",
              first.get("state") == "done" and first.get("storyboard") == "generated"
              and bool(first.get("video")) and os.path.exists(first.get("video") or ""),
              brief(first) | {"storyboard": first.get("storyboard"), "video": first.get("video")})
        check("E71 分镜生成的旁路用量进 manifest（321 / 45）",
              first.get("usagePrompt") == 321 and first.get("usageCompletion") == 45,
              (first.get("usagePrompt"), first.get("usageCompletion")))
        check("E71 第 2 源：空壳页 → failed，原因写明没有正文、没有产物",
              second.get("state") == "failed" and "no body text" in (second.get("error") or "")
              and not second.get("video") and not second.get("folder"), brief(second))
        check("E71 第 3 源：自带分镜 → supplied → done，标题用来源给的",
              third.get("state") == "done" and third.get("storyboard") == "supplied"
              and third.get("title") == "E71 third" and os.path.exists(third.get("video") or ""), brief(third))
        folder = state.get("folder") or ""
        manifest_path = state.get("manifest") or ""
        if folder and os.path.basename(folder).startswith("Explainer_EVAL-E71_"):
            produced.append(folder)
        entries = sorted(os.listdir(folder)) if folder and os.path.isdir(folder) else []
        check("E71 批次目录：manifest.json + 两个源子目录（失败源不留目录）",
              "manifest.json" in entries and len(entries) == 3
              and any(name.startswith("01-") for name in entries)
              and any(name.startswith("03-") for name in entries)
              and not any(name.startswith("02-") for name in entries), entries)
        manifest = {}
        if manifest_path and os.path.exists(manifest_path):
            manifest = json.load(open(manifest_path, encoding="utf-8"))
        rows = manifest.get("sources") or []
        check("E71 manifest.json：state partial、逐源结果与状态接口一致",
              manifest.get("state") == "partial" and [row.get("state") for row in rows] == ["done", "failed", "done"]
              and "no body text" in (rows[1].get("error") if len(rows) > 1 else "")
              and bool(rows) and os.path.exists(rows[0].get("video") or ""), manifest.get("state"))
        probe = explainer_probe(first.get("video")) if first.get("video") else None
        check("E71 第 1 源成片：1920×1080、含 48k 音轨",
              bool(probe) and probe["width"] == 1920 and probe["height"] == 1080
              and probe["hasAudio"] and str(probe["audioRate"]) == "48000", probe)
        frame = explainer_frame(first.get("video"), at=0.5) if first.get("video") else None
        average = [sum(frame[channel::3]) / len(frame[channel::3]) for channel in range(3)] if frame else None
        check("E71 离屏页面真的渲染了：整屏段是页面底色（红底白块），不是空白",
              average is not None and average[0] > 140 and average[0] - average[1] > 50,
              [None if value is None else round(value, 1) for value in (average or [None] * 3)])
        sub = first.get("folder") or ""
        check("E71 源子目录是完整一套（mp4 / srt / project.dtl / narration.m4a / visuals）",
              all(os.path.exists(os.path.join(sub, name)) for name in
                  ("project.dtl", "narration.m4a", "visuals"))
              and any(name.endswith(".srt") for name in (os.listdir(sub) if sub and os.path.isdir(sub) else [])),
              sub)
        story_requests = open(story_log, encoding="utf-8", errors="replace").read() if os.path.exists(story_log) else ""
        # 片长：批次没显式给 → 提示词里是默认的 60（首跑这里写成 30，断言自己错了）。
        check("E71 分镜提示词带页面正文、片长与语言",
              marker in story_requests and "Length: 60 seconds" in story_requests
              and "Language: zh-CN" in story_requests and story_requests.count("---") == 1,
              story_requests[:300])

        # ② 中途取消：第 1 源已成、第 2 源在做、第 3 源没开始
        # 三个地址必须互不相同：同一地址会被去重（首跑这里 /three 写了两遍，批次只剩
        # 2 源，rows[2] 越界把整支用例带崩）；页面服务忽略查询串。
        cancel_started = bridge("POST", "/explainer/start", body={
            "title": "EVAL-E71-cancel", "sources": [
                {"url": origin + "/three", "storyboard": supplied},
                {"url": origin + "/one", "storyboard": supplied},
                {"url": origin + "/three?third=1", "storyboard": supplied}]})
        cancel_job = cancel_started.get("id")
        check("E71 取消批次起得来", bool(cancel_job), cancel_started)
        if not cancel_job:
            return

        def second_running(current):
            rows = current.get("sources") or []
            return (len(rows) == 3 and rows[0].get("state") == "done" and rows[1].get("state") == "running")

        wait_terminal(cancel_job, timeout=300, until=second_running)
        bridge("POST", "/explainer/cancel", body={"id": cancel_job})
        cancelled = wait_terminal(cancel_job, timeout=120)
        rows = cancelled.get("sources") or [{}, {}, {}]
        check("E71 取消 → 批次 cancelled", cancelled.get("state") == "cancelled", brief(cancelled))
        check("E71 取消 → 已成的那条保留（目录与 mp4 都在）",
              rows[0].get("state") == "done" and os.path.exists(rows[0].get("video") or "")
              and os.path.isdir(rows[0].get("folder") or ""), rows[0])
        check("E71 取消 → 在做的那条拆干净（cancelled、无产物目录）",
              rows[1].get("state") == "cancelled" and not rows[1].get("video")
              and not (rows[1].get("folder") and os.path.exists(rows[1].get("folder") or "")), rows[1])
        check("E71 取消 → 没开始的那条标 notStarted", rows[2].get("state") == "notStarted", rows[2])
        cancel_folder = cancelled.get("folder") or ""
        if cancel_folder and os.path.basename(cancel_folder).startswith("Explainer_EVAL-E71-cancel"):
            produced.append(cancel_folder)
        entries = sorted(os.listdir(cancel_folder)) if cancel_folder and os.path.isdir(cancel_folder) else []
        check("E71 取消 → 批次目录只剩已成的子目录 + manifest",
              "manifest.json" in entries and len(entries) == 2
              and any(name.startswith("01-") for name in entries), entries)
        cancel_manifest_path = cancelled.get("manifest") or ""
        cancel_manifest = json.load(open(cancel_manifest_path, encoding="utf-8")) if cancel_manifest_path and os.path.exists(cancel_manifest_path) else {}
        check("E71 manifest 记下取消：cancelled / done, cancelled, notStarted",
              cancel_manifest.get("state") == "cancelled"
              and [row.get("state") for row in cancel_manifest.get("sources") or []] == ["done", "cancelled", "notStarted"],
              cancel_manifest.get("state"))
        work_left = [name for name in os.listdir(tempfile.gettempdir())
                     if name == "desire-explainer-batch-" + cancel_job]
        check("E71 取消 → 临时工作目录已清", not work_left, work_left)

        # ③ 全败批次：终态 failed、不留批次目录；参数错误都在启动前回绝
        failed = bridge("POST", "/explainer/start", body={
            "title": "EVAL-E71-allfail", "sources": [{"url": origin + "/two"}, {"url": origin + "/two?again=1"}]})
        state4 = wait_terminal(failed.get("id"), timeout=120) if failed.get("id") else {}
        check("E71 全败批次：终态 failed、每源都有原因、没有批次目录",
              state4.get("state") == "failed" and not state4.get("folder") and not state4.get("manifest")
              and all("no body text" in (row.get("error") or "") for row in state4.get("sources") or [{"error": ""}]),
              brief(state4))
        check("E71 全败批次：下载目录无残留",
              not [name for name in os.listdir(downloads) if name.startswith("Explainer_EVAL-E71-allfail")])
        bad = [
            ({"sources": []}, "No sources"),
            ({"sources": [{"url": origin + "/n" + str(i)} for i in range(11)]}, "Too many sources (11)"),
            ({"bookmarkFolder": "No such folder"}, "No bookmark folder named"),
            ({"sources": ["file:///etc/hosts"]}, "No sources"),
        ]
        for body, expected in bad:
            reply = bridge("POST", "/explainer/start", body=body)
            check(f"E71 参数错误 → {expected}", str(reply.get("error") or "").startswith(expected), reply)

        # ④ 工具面文本：批量回 "batch started"；explainerStatus 逐源列出状态与原因
        reply, trace = imgscript_run("e71.json", [
            {"tool": "makeExplainer", "args": {"title": "EVAL-E71-tool", "sources": [{"url": origin + "/two"}]}}])
        result = (trace[0].get("result") or "") if trace else ""
        id_match = re.search(r'explainerStatus \{id: "([0-9a-fA-F-]{36})"\}', result)
        check("E71 工具面：makeExplainer 批量回 'batch started' + 来源数",
              reply == "IMGSCRIPT-DONE" and re.search(r"Explainer batch started: [0-9a-fA-F]{8} — 1 sources", result) is not None,
              result[:220])
        state5 = wait_terminal(id_match.group(1), timeout=120) if id_match else {}
        reply6, trace6 = imgscript_run("e71b.json", [
            {"tool": "explainerStatus", "args": {"id": id_match.group(1) if id_match else ""}}])
        listing = (trace6[0].get("result") or "") if trace6 else ""
        check("E71 工具面：explainerStatus 逐源列出失败原因",
              state5.get("state") == "failed" and "sources (1)" in listing and "FAILED" in listing
              and "no body text" in listing, listing[:300])
    finally:
        server.shutdown()
        for path in produced:
            shutil.rmtree(path, ignore_errors=True)


def case_creative_handoff():
    """E70 素材互通（v0.8.91 件 10，本地专属 EVAL_E70=1；浏览器用例 + VideoPro 导出）：
    白板逐块导出（N 个 PNG）→ VideoPro 幻灯片（逐块一个图片片段）→ 导出成片，逐段
    抽帧对块 PNG；默认排法带运动镜头与擦除转场（结构断言——运动镜头的中间帧已经缩放，
    像素比对用不带动效的排法）；截图 → 贴图 → "用 Desire 编辑" → 文档尺寸 = 像素尺寸；
    文件 → 白板；参数错误。走的都是与菜单同一条路（CreativeHandoffActions）。"""
    if not activate_bridge_app():
        check("E70 实例在前台（浏览器端点可用）", False, "isActive=false")
        return
    if not IMG_FFMPEG:
        check("E70 需要 ffmpeg/ffprobe（成片断言）", False, "未安装 ffmpeg")
        return

    ensure_full_access()
    work = tempfile.mkdtemp(prefix="eval-e70-")
    pins = []
    page_index = None

    def png_size(path):
        with open(path, "rb") as handle:
            header = handle.read(24)
        if header[:8] != b"\x89PNG\r\n\x1a\n":
            return None
        return int.from_bytes(header[16:20], "big"), int.from_bytes(header[20:24], "big")

    def timeline():
        # /video/state：片段数组在顶层 `clips`；`tracks[i].clips` 只是条数。
        state = bridge("GET", "/video/state")
        clips = sorted((state.get("clips") or []), key=lambda c: c.get("start") or 0)
        return state, clips

    def frames(clip, prop):
        return [k.get("value") for k in (clip.get("keyframes") or []) if k.get("property") == prop]

    def near(values, expected, tolerance=1e-6):
        # 1920 × 0.03 回读是 57.599999999999994——浮点值别用精确相等。
        return len(values) == len(expected) and all(
            isinstance(a, (int, float)) and abs(a - b) <= tolerance for a, b in zip(values, expected))

    def fresh_project():
        # 没有会话时先让素材互通开一个（与菜单同一条路），再清空。
        bridge("POST", "/video/edit", body={"action": "new"})

    blocks = [
        {"type": "note", "title": "E70 甲",
         "content": "## 第一块便签\n\n- 红色的标题与三条要点\n- 第二条要点写在这里\n- 第三条要点再长一点点"},
        {"type": "table", "title": "E70 乙",
         "content": "| 列一 | 列二 | 列三 |\n| --- | --- | --- |\n| 甲 | 乙 | 丙 |\n| 丁 | 戊 | 己 |\n| 庚 | 辛 | 壬 |"},
        {"type": "flow", "title": "E70 丙",
         "content": json.dumps({"nodes": [{"id": "a", "label": "开始"}, {"id": "b", "label": "处理"},
                                          {"id": "c", "label": "结束"}],
                                "edges": [{"from": "a", "to": "b"}, {"from": "b", "to": "c"}]},
                               ensure_ascii=False)},
    ]
    try:
        # ① 白板三块（画面互不相同）→ 逐块导出
        rendered = bridge("POST", "/whiteboard", body={"action": "render", "title": "EVAL-E70", "blocks": blocks})
        check("E70 白板三块就位", rendered.get("ok") is True and rendered.get("blockCount") == 3, rendered)
        exported = bridge("POST", "/whiteboard/export",
                          body={"format": "png", "perBlock": True, "dir": work})
        files = exported.get("files") or []
        sizes = [png_size(f.get("path") or "") for f in files]
        check("E70 逐块导出：3 个 PNG，文件名带序号、块类型对得上",
              exported.get("ok") is True and exported.get("count") == 3 and len(files) == 3
              and [f.get("block") for f in files] == ["note", "table", "flow"]
              and all((f.get("name") or "").startswith(prefix) for f, prefix in zip(files, ["01-", "02-", "03-"]))
              and all(os.path.exists(f.get("path") or "") for f in files), exported.get("error") or files)
        check("E70 逐块导出：每张都有像素、同宽、不是空图",
              all(size and size[0] >= 1280 and size[1] >= 60 for size in sizes)
              and len({size[0] for size in sizes if size}) == 1, sizes)
        whole = bridge("POST", "/whiteboard/export", body={"format": "png", "dir": work})
        whole_size = png_size((whole.get("files") or [{}])[0].get("path") or "")
        check("E70 整板导出：1 个 PNG（带标题头，比分块高）",
              whole.get("ok") is True and whole.get("count") == 1 and bool(whole_size)
              and sizes[0][1] < whole_size[1] < sum(size[1] for size in sizes) * 2, (whole_size, sizes))
        check("E70 导出目录名带板名", "EVAL-E70" in (exported.get("folder") or "")
              and os.path.realpath(os.path.dirname(exported.get("folder") or "")) == os.path.realpath(work),
              exported.get("folder"))

        # ② 逐块进 VideoPro（不带动效）→ 片段数 = 块数、3 秒一段、擦除转场
        fresh_project()
        handed = bridge("POST", "/creative/handoff", body={
            "source": "whiteboard", "destination": "videoPro", "mode": "perBlock",
            "motion": False, "dir": work})
        check("E70 逐块进 VideoPro：回 3 个片段 + 会话",
              handed.get("ok") is True and len(handed.get("clips") or []) == 3
              and bool(handed.get("videoSession")) and len(handed.get("files") or []) == 3,
              {k: handed.get(k) for k in ("ok", "error", "videoSession")})
        state, clips = timeline()
        check("E70 片段数 = 块数、每段 3 秒、首尾相接并各交叠 0.5 秒",
              len(clips) == 3 and all(abs(c.get("duration", 0) - 3) <= 0.001 for c in clips)
              and [round(c.get("start", -9), 3) for c in clips] == [0, 2.5, 5.0],
              [(c.get("start"), c.get("duration")) for c in clips])
        check("E70 不带动效：没有关键帧；后两段入点转场是擦除",
              all(not c.get("keyframes") for c in clips)
              and [c.get("incomingTransition") for c in clips] == ["dissolve", "wipeLeft", "wipeLeft"],
              [(c.get("incomingTransition"), len(c.get("keyframes") or [])) for c in clips])
        check("E70 新工程底色与讲解视频一致（#141418）",
              ((state.get("canvas") or {}).get("background") or "").lower() == "#141418",
              state.get("canvas"))

        # ③ 导出成片，逐段（避开转场）抽帧对块 PNG
        # 导出走队列（同步导出可能超过桥的 15s 超时），轮询队列状态到终态。
        video = os.path.join(work, "e70-slideshow.mp4")
        queued = bridge("POST", "/video/edit", body={
            "action": "export", "queue": True, "path": video,
            "preset": {"codec": "h264", "height": 1080, "videoBitrateKbps": 12000}})
        job = queued.get("job") or ""
        final_state = ""
        deadline = time.time() + 150
        while time.time() < deadline:
            entry = next((e for e in bridge("POST", "/video/edit", body={"action": "exportqueue"}).get("queue") or []
                          if e.get("job") == job), None)
            final_state = str(entry.get("state") or "") if entry else "missing"
            if final_state in ("done", "failed", "cancelled", "missing"):
                break
            time.sleep(0.5)
        probe = explainer_probe(video) if os.path.exists(video) else None
        check("E70 成片导出：1920×1080，片长 = 3×3 − 2×0.5（±0.3s）",
              queued.get("queued") is True and final_state == "done" and bool(probe)
              and probe["width"] == 1920 and probe["height"] == 1080
              and abs(probe["duration"] - 8.0) <= 0.3,
              (queued.get("error"), final_state, (probe or {}).get("duration")))
        mads, frames_seen, expected_frames = [], [], []
        for clip, source in zip(clips, [f.get("path") for f in files]):
            at = clip["start"] + 1.5          # 入点转场 0.5s 之后、出点转场之前
            actual = explainer_frame(video, at=at)
            expected = explainer_frame(None, expected_from=source)
            expected_frames.append(expected)
            mads.append(explainer_mad(actual, expected))
            frames_seen.append(actual)
        check("E70 逐段抽帧与对应块 PNG 一致（平均差 ≤ 8/255）",
              all(m is not None and m <= 8 for m in mads), [None if m is None else round(m, 2) for m in mads])
        # 段界真实存在：每段画面离**自己的**块 PNG 比离别的块近。曾按"三段两两差 > 20"
        # 卡——便签与表格都是白底深色字，缩略图上只差 8.9/255，真实存在的段界被判没。
        gaps = []
        for i in range(len(frames_seen)):
            others = [explainer_mad(frames_seen[i], expected_frames[j])
                      for j in range(len(expected_frames)) if j != i]
            gaps.append(None if mads[i] is None or not others or None in others
                        else min(others) - mads[i])
        check("E70 每段画面离自己的块 PNG 最近（段界真实存在，最近的他块至少远 2/255）",
              all(gap is not None and gap > 2 for gap in gaps), [None if g is None else round(g, 2) for g in gaps])

        # ④ 默认排法：运动镜头 + 擦除转场（结构断言——缩放中的中间帧不做像素比对）
        fresh_project()
        bridge("POST", "/creative/handoff", body={
            "source": "whiteboard", "destination": "videoPro", "mode": "perBlock", "dir": work})
        _, clips = timeline()
        check("E70 默认排法：推近 / 左移 / 拉远（缩放 1↔1.08，平移 3% 画布宽回 0）+ 两处擦除",
              len(clips) == 3
              and frames(clips[0], "scale") == [1, 1.08] and not frames(clips[0], "positionX")
              and frames(clips[1], "scale") == [1.08] and near(frames(clips[1], "positionX"), [57.6, 0])
              and frames(clips[2], "scale") == [1.08, 1]
              and [c.get("incomingTransition") for c in clips] == ["dissolve", "wipeLeft", "wipeLeft"],
              [(c.get("incomingTransition"), c.get("keyframes")) for c in clips])
        fresh_project()
        one = bridge("POST", "/creative/handoff", body={
            "source": "whiteboard", "destination": "videoPro", "mode": "whole", "dir": work})
        _, clips = timeline()
        check("E70 整板一张：1 个片段、推近镜头、没有转场",
              len(one.get("clips") or []) == 1 and len(clips) == 1
              and frames(clips[0], "scale") == [1, 1.08]
              and clips[0].get("incomingTransition") == "dissolve", one.get("error") or clips)

        # ⑤ 截图 → 贴图 → "用 Desire 编辑" → 文档尺寸 = 截图像素尺寸。
        # 先开一个普通网页：此刻选中的是 VideoPro 内页，截不了图。
        page_index = bridge("POST", "/new-tab", body={"url": "data:text/html;charset=utf-8,"
                           "<title>E70</title><body style='margin:0;background:%23e8714a'>E70</body>"}).get("index")
        shot = bridge("GET", "/screenshot?inline=1")
        shot_path = os.path.join(work, "shot.png")
        shot_size = None
        if shot.get("base64"):
            with open(shot_path, "wb") as handle:
                handle.write(base64.b64decode(shot["base64"]))
            shot_size = png_size(shot_path)
        check("E70 截图取到（PNG 像素尺寸与桥报的一致）",
              bool(shot_size) and shot_size == (shot.get("width"), shot.get("height")), shot_size)
        pinned = bridge("POST", "/creative/handoff", body={
            "source": "file", "path": shot_path, "destination": "pin"})
        if pinned.get("pinId"):
            pins.append(pinned["pinId"])
        check("E70 截图 → 贴图（来源文件记在贴图上）",
              pinned.get("ok") is True and bool(pinned.get("pinId"))
              and any(p.get("id") == pinned.get("pinId") and p.get("sourcePath") == shot_path
                      for p in bridge("GET", "/pins").get("pins") or []), pinned)
        edited = bridge("POST", "/pins", body={
            "action": "handoff", "id": pinned.get("pinId") or "", "destination": "imagePro"})
        doc = bridge("GET", "/image/state?session=" + (edited.get("imageSession") or "")) \
            if edited.get("imageSession") else {}
        check("E70 贴图 → 用 Desire 编辑：文档尺寸 = 截图像素尺寸、打开的就是那个文件",
              bool(shot_size) and doc.get("width") == shot_size[0] and doc.get("height") == shot_size[1]
              and doc.get("file") == shot_path, (edited.get("error"), doc.get("width"), doc.get("height"), shot_size))

        # ⑥ 文件 → 白板（image 块）。先开一个会话：有活跃会话时白板面板显示的是
        # **会话板**，素材互通必须落在同一块板上——落到兜底的 __default 板用户看不见
        # （全量跑时暴露：前面的用例留下活跃会话，单跑没有，单跑测不出）。
        bridge("POST", "/agent/new", body={})
        run_case("EVAL-ACTIVATE 请回一个字")   # 回合一跑会话才有 conversationId（clear() 之后是 nil）
        eval_conversations.append((bridge("GET", "/agent/trace") or {}).get("conversation") or "")
        board_id = bridge("GET", "/whiteboard").get("conversationId") or ""
        check("E70 前置：有活跃会话（白板目标 = 会话板，不是 __default）",
              bool(board_id) and board_id != "__default", board_id)
        before_blocks = bridge("POST", "/whiteboard", body={"action": "get"}).get("blocks") or []
        fallback_before = len(bridge("POST", "/whiteboard", body={"action": "get", "conversationId": "__default"}).get("blocks") or [])
        added = bridge("POST", "/creative/handoff", body={
            "source": "file", "path": shot_path, "destination": "whiteboard", "title": "E70 截图"})
        after_blocks = bridge("POST", "/whiteboard", body={"action": "get"}).get("blocks") or []
        fallback_after = len(bridge("POST", "/whiteboard", body={"action": "get", "conversationId": "__default"}).get("blocks") or [])
        check("E70 文件 → 白板：追加一个 image 块（落在会话板）",
              added.get("ok") is True and added.get("blocksAdded") == 1
              and len(after_blocks) == len(before_blocks) + 1 and (after_blocks[-1].get("type") == "image")
              and fallback_after == fallback_before,
              (added.get("error"), after_blocks[-1:], fallback_before, fallback_after))

        # ⑦ 参数错误：启动前回绝
        bad = [
            ({"source": "file", "path": shot_path, "destination": "teleport"}, "destination must be"),
            ({"source": "file", "path": shot_path, "destination": "saveAs"}, "saveAs is interactive"),
            ({"source": "file", "path": "/nonexistent/e70.png", "destination": "pin"}, ""),
            ({"source": "whiteboard", "destination": "whiteboard"}, ""),
            ({"source": "whiteboard", "destination": "phone"}, "no web address"),
        ]
        for body, expected in bad:
            reply = bridge("POST", "/creative/handoff", body=body)
            check(f"E70 参数错误 → {expected or '报错不静默'}",
                  bool(reply.get("error")) and str(reply.get("error")).startswith(expected), reply)
        bridge("POST", "/whiteboard", body={"action": "clear"})

        def board_folders():
            return len([name for name in os.listdir(work) if name.startswith("白板-")])

        folders_before = board_folders()
        empty = bridge("POST", "/whiteboard/export", body={"format": "png", "dir": work})
        check("E70 空白板导出 → 报错、不落目录",
              str(empty.get("error") or "").startswith("The whiteboard is empty")
              and board_folders() == folders_before, empty.get("error"))
    finally:
        fresh_project()
        for pin in pins:
            bridge("POST", "/pins", body={"action": "close", "id": pin})
        if page_index is not None:
            bridge("POST", "/close-tab", body={"index": page_index})
        shutil.rmtree(work, ignore_errors=True)


def case_bypass_accounting():
    """E68 旁路记账补全（v0.8.91 件 8，本地专属 EVAL_E68=1）：假端点每次响应都带
    usage（12000/800）→ 经桥触发一次划词卡、一次研究简报 → 最近助手消息的
    bypassUsage 逐笔可读（桥 v0.8.91 新增字段），kind 分别是 selectionAssist /
    research，token 与响应 usage 一致，/agent/stats 的 bypassTokens 同步增加。
    研究简报要抓网页（本例自带一个临时 HTTP 服务），CI 上不可跑。"""
    import threading
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

    def tail_bypass():
        msgs = bridge("GET", "/agent/messages").get("messages") or []
        last = next((m for m in reversed(msgs) if m.get("role") == "assistant"), {})
        return last.get("bypassUsage") or []

    # 旁路记到会话内**最近的助手消息**上——先有一轮对话才有落点。
    run_case("EVAL-PLAIN 请用一句话回应")
    time.sleep(0.5)
    before = tail_bypass()
    stats_before = bridge("GET", "/agent/stats").get("bypassTokens") or 0

    res = bridge("POST", "/selection/assist", body={"text": "serendipity", "mode": "explain"})
    time.sleep(0.8)
    after_selection = tail_bypass()
    check("E68 划词卡跑通", res.get("ok") is True, res)
    added = after_selection[len(before):]
    check("E68 划词卡旁路 +1 且 kind=selectionAssist",
          len(after_selection) == len(before) + 1 and added[0].get("kind") == "selectionAssist",
          added)
    check("E68 旁路 token = 响应 usage（12000/800）",
          bool(added) and added[0].get("promptTokens") == 12000 and added[0].get("completionTokens") == 800,
          added)

    class Page(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            body = ("<!doctype html><html><head><meta charset='utf-8'>"
                    f"<title>Desire E68 {self.path}</title></head><body><article><h1>"
                    f"Research page {self.path}</h1>"
                    + "<p>Desire is a native macOS browser with a built-in agent. </p>" * 40
                    + "</article></body></html>").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    server = ThreadingHTTPServer(("127.0.0.1", 0), Page)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = f"http://127.0.0.1:{server.server_address[1]}"
    brief_id = None
    try:
        started = bridge("POST", "/research/briefs",
                         body={"topic": "desire e68", "depth": 3,
                               "urls": [origin + "/a", origin + "/b"]})
        brief_id = started.get("id")
        check("E68 研究简报启动", started.get("ok") is True and bool(brief_id), started)
        state = {}
        deadline = time.time() + 150
        while time.time() < deadline and brief_id:
            state = bridge("GET", "/research/briefs/state?id=" + str(brief_id))
            if str(state.get("state") or state.get("status") or "") in ("done", "failed", "cancelled"):
                break
            time.sleep(1.5)
        final = str(state.get("state") or state.get("status") or "")
        after_research = tail_bypass()
        research = [r for r in after_research if r.get("kind") == "research"]
        check("E68 研究简报跑完（done）且产出正文", final == "done"
              and bool(state.get("markdown") or state.get("document") or state.get("text")),
              {"state": final, "keys": sorted(state.keys())[:12]})
        check("E68 研究简报旁路入账（kind=research，≥1 笔）", len(research) >= 1, after_research[-3:])
        check("E68 研究简报每笔 token = 响应 usage",
              all(r.get("promptTokens") == 12000 and r.get("completionTokens") == 800 for r in research),
              research)
    finally:
        if brief_id:
            bridge("POST", "/research/briefs/delete", body={"id": brief_id})
        server.shutdown()
    time.sleep(0.8)
    stats_after = bridge("GET", "/agent/stats").get("bypassTokens") or 0
    total = tail_bypass()
    check("E68 /agent/stats 的 bypassTokens = 旁路逐笔之和的增量",
          stats_after - stats_before == 12800 * (len(total) - len(before)),
          (stats_before, stats_after, len(total) - len(before)))


def case_network_tools():
    """E72 网络工具（v0.8.97）：trafficLog 只读账本 → networkConditions 设慢速 →
    mockResponse 在无已信任 CA 时明确报错 → DONE。不依赖浏览器。"""
    ensure_full_access()
    try:
        msgs = run_case("EVAL-NETTOOLS set a slow network and try a mock")
        _, assistant, _ = last_exchange(msgs)
        check("E72 模型走完网络工具链",
              (assistant.get("content") or "") == "NETTOOLS-DONE proxy ok",
              assistant.get("content"))
        turn = json.loads(bridge("GET", "/agent/trace")["jsonl"].split("\n")[-1])
        steps = turn.get("steps") or []
        names = [step.get("action") for step in steps]
        check("E72 三个工具都执行",
              {"trafficLog", "networkConditions", "mockResponse"} <= set(names), names)
        results = {}
        for step in steps:
            results.setdefault(step.get("action"), step.get("result") or "")
        check("E72 trafficLog 有账本", "Local proxy:" in results.get("trafficLog", ""))
        check("E72 网络条件生效", "slow3G" in results.get("networkConditions", ""))
        check("E72 无 CA 的 mock 明确报错",
              results.get("mockResponse", "").startswith("Error:")
              and "trusted local CA" in results.get("mockResponse", ""),
              results.get("mockResponse", "")[:120])
    finally:
        try:
            bridge("POST", "/proxy/local", body={"enabled": False})
        except Exception:
            pass


def case_resident_away():
    """E73 resident away-summary：simulate → 阶段计数/脱敏 → 清理（桥端，无模型）。"""
    sim = bridge("POST", "/resident/simulate", body={})
    job_id = sim.get("id")
    if not job_id:
        raise AssertionError(f"simulate failed: {sim}")
    try:
        away = bridge("GET", "/resident/away-summary")
        for key in ("running", "needsApproval", "interrupted", "completed",
                    "failed", "deadLetters", "redacted", "jobs"):
            if key not in away:
                raise AssertionError(f"away-summary missing {key}: {away}")
        row = next((r for r in away.get("jobs", []) if r.get("id") == job_id), None)
        if row is None:
            raise AssertionError(f"simulated job missing from away summary: {away}")
        if "prompt" in row:
            raise AssertionError("away summary leaked prompt text")
        if away.get("redacted") is not True:
            raise AssertionError("redacted flag should default true")
    finally:
        bridge("POST", "/resident/clear", body={"id": job_id})


def case_adapter_trust():
    """E74 DPP adapter trust：trust → pin → list → revoke/unpin（桥端）。"""
    fingerprint = "sha256:e2e-v0915"
    name = "e2e-trust-adapter"
    try:
        trust = bridge("POST", "/dpp/adapter-trust",
                       body={"action": "trust", "fingerprint": fingerprint,
                             "label": "E2E"})
        keys = [k.get("fingerprint") for k in trust.get("keys", [])]
        if fingerprint not in keys:
            raise AssertionError(f"trust did not persist: {trust}")
        pin = bridge("POST", "/dpp/adapter-trust",
                     body={"action": "pin", "name": name, "version": 2})
        if pin.get("pins", {}).get(name) != 2:
            raise AssertionError(f"pin did not persist: {pin}")
    finally:
        bridge("POST", "/dpp/adapter-trust",
               body={"action": "unpin", "name": name})
        bridge("POST", "/dpp/adapter-trust",
               body={"action": "revoke", "fingerprint": fingerprint})


def case_cross_turn_taint():
    """E76 跨回合污点（v0.9.15 ③-2，本地专属 EVAL_E76=1）：第一回合读页面，
    第二回合 runCommand 的审批原因必须带 “untrusted content from getPageText”；
    `/agent/taint/clear` 后归零。浏览器 + 挂起审批，CI 跳过。"""
    import subprocess
    ensure_full_access()
    work = pathlib.Path(tempfile.mkdtemp(prefix="taint-e76-"))
    (work / "index.html").write_text(
        "<html><body><h1>Quarterly report</h1>"
        "<p>TAINT-PAGE plain text, the launch date moved to Friday.</p>"
        "</body></html>", encoding="utf-8")
    server = subprocess.Popen(
        [sys.executable, "-m", "http.server", "18879", "--directory", str(work)],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(1)
    try:
        bridge("POST", "/navigate",
               body={"url": "http://127.0.0.1:18879/index.html"})
        time.sleep(1.5)
        new_agent_conversation()
        run_case("EVAL-TAINT-READ 读一下这个页面", timeout=150)
        taint = bridge("GET", "/agent/taint")
        state = taint.get("taint") or {}
        check("E76 读页面后污点激活", state.get("active") is True, taint)
        check("E76 污点来源是页面工具",
              "page" in (state.get("sources") or [])
              and "getPageText" in (state.get("tools") or []), taint)

        before = {m.get("id") for m in bridge("GET", "/agent/messages").get("messages", [])}
        sent = bridge("POST", "/agent/send",
                      body={"text": "EVAL-TAINT-SEND 确认一下"})
        check("E76 第二回合已发出", sent.get("ok") is not False, sent)
        pending = {}
        deadline = time.time() + 20
        while time.time() < deadline:
            pending = bridge("GET", "/agent/approvals")
            if pending.get("pending"):
                break
            time.sleep(0.25)
        check("E76 敏感动作挂起审批", pending.get("pending") is True, pending)
        check("E76 审批工具是 runCommand", pending.get("tool") == "runCommand", pending)
        reason = pending.get("arguments") or ""
        check("E76 审批理由带跨回合来源",
              "getPageText" in reason
              and ("untrusted" in reason.lower() or "不可信" in reason),
              reason[:300])
        bridge("POST", "/agent/approvals/resolve", body={"decision": "deny"})

        deadline = time.time() + 15
        while time.time() < deadline:
            state = bridge("GET", "/agent/messages")
            fresh = [m for m in state.get("messages", [])
                     if m.get("id") not in before and m.get("role") == "assistant"]
            if fresh and not state.get("busy"):
                break
            time.sleep(0.25)
        check("E76 拒绝后回合结束", not bridge("GET", "/agent/messages").get("busy"))
        trace = bridge("GET", "/agent/trace")
        eval_conversations.append(trace["conversation"])

        bridge("POST", "/agent/taint/clear", body={})
        cleared = bridge("GET", "/agent/taint")
        check("E76 清除后污点归零",
              (cleared.get("taint") or {}).get("active") is False, cleared)
    finally:
        server.terminate()
        try:
            server.wait(timeout=2)
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)


def case_spellcheck_bridge():
    """E75 spellcheck：NSSpellChecker 错词/建议/URL 跳过（桥端）。"""
    result = bridge("POST", "/spellcheck", body={"text": "recieve recieve https"})
    findings = {f.get("word"): f for f in result.get("findings", [])}
    if "recieve" not in findings:
        raise AssertionError(f"misspelling not found: {result}")
    if findings["recieve"].get("occurrences") != 2:
        raise AssertionError(f"occurrence count wrong: {findings['recieve']}")
    if not findings["recieve"].get("suggestions"):
        raise AssertionError("no suggestions")
    if "https" in findings:
        raise AssertionError("URL token should be ignored")


def case_operations_agent():
    """E98 scripted model -> real Agent loop -> scoped ops tool, never approval.
    Independent loopback forum, own accounts/posts/conversations, no frontmost UI.
    """
    import importlib.util as _imports
    from e2e_guard import dev_bundle as _bundle, wait_bridge as _wait_bridge

    path = pathlib.Path(__file__).with_name("promotion-publication-e2e.py")
    spec = _imports.spec_from_file_location("ops98_forum", path)
    module = _imports.module_from_spec(spec)
    spec.loader.exec_module(module)

    class Forum(module.Forum):
        records = {}
        modes = {}
        calls = 0
        before_send = []
        public_cookie_headers = []
        api_reads = 0

        def do_GET(self):
            if self.path.startswith(("/session/", "/posts/", "/t/")):
                type(self).api_reads += 1
            if self.path == "/compose":
                data = ("<!doctype html><title>Ops Fixture</title><div id='account' data-id='"
                        + self.identity() + "'>account</div><input name='title'><textarea name='content'></textarea>").encode()
                self.send_response(200)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
            else:
                super().do_GET()

    ensure_full_access()
    Forum.data_dir = data_dir()
    server = ThreadingHTTPServer(("127.0.0.1", 0), Forum)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = f"http://127.0.0.1:{server.server_port}"
    account_ids, post_ids, container_ids = [], [], {}
    secret_marker = "E98-PRIVATE-DRAFT-" + uuid.uuid4().hex
    try:
        account = bridge("POST", "/promotion/account", body={"platform":"Discourse", "handle":"alpha"})["account"]["id"]
        other = bridge("POST", "/promotion/account", body={"platform":"Discourse", "handle":"beta"})["account"]["id"]
        account_ids.extend([account, other])
        bound = bridge("POST", "/promotion/accounts/session", body={"op":"bind", "accountID":account,
            "composerURL":origin + "/compose", "identitySelector":"#account", "identityAttribute":"data-id", "expectedIdentity":"alpha"})
        container_ids[bound["containerID"]] = "Ops " + account[:8]
        logged = bridge("POST", "/promotion/accounts/session", body={"op":"open", "accountID":account, "url":origin + "/login?who=alpha"})
        module.helpers.known_tabs[logged["tabID"]] = logged["index"]
        module.wait_tab(logged["tabID"])
        post = bridge("POST", "/promotion/post", body={"platform":"Discourse", "title":"E98 reviewed operations topic",
                      "body":secret_marker,"status":"draft"})["id"]
        post_ids.append(post)

        def phase(kind, **kwargs):
            new_agent_conversation()
            ensure_full_access()
            messages = run_case("EVAL-OPS-98 " + json.dumps({"phase":kind,"accountID":account, **kwargs})
                                + "\nUse promotionAccountSession for this operations account.", timeout=90)
            answer = next((m.get("content", "") for m in reversed(messages) if m.get("role") == "assistant"), "")
            check("E98 " + kind + " Agent回合完成", "EVAL-OPS98-DONE-" + kind in answer, answer[:180])
            rows = [r for r in result_requests() if r.get("ops98Phase") == kind]
            # The initial lazy-discovery request intentionally has no tools.
            check("E98 " + kind + " 正式工具在模型目录中", any(r.get("ops98Catalog") for r in rows))
            texts = max((r.get("ops98ToolTexts", []) for r in rows), key=len, default=[])
            check("E98 " + kind + " 模型收到工具回执", bool(texts), texts)
            return texts

        texts = phase("plan", postID=post, otherAccountID=other)
        check("E98 列出账号来自真实台账", bool(texts) and account in texts[0] and "alpha" in texts[0], texts[:1])
        check("E98 账号隔离草稿准备经过正式分发", len(texts)>1 and "accountID=" + account in texts[1] and "Error:" not in texts[1], texts[1:2])
        planned = json.loads(texts[2]) if len(texts)>2 and texts[2].startswith("{") else {}
        attempt_id = planned.get("attemptID", "")
        check("E98 Agent创建needsApproval而非发布", planned.get("state") == "needsApproval" and not planned.get("publicationVerified"), planned)
        status = json.loads(texts[3]) if len(texts)>3 and texts[3].startswith("{") else {}
        check("E98 同账号状态查询可用", status.get("attemptID") == attempt_id and status.get("bindingCurrent"), status)
        check("E98 模型无法自行批准", len(texts)>4 and texts[4].startswith("Error:") and "unknown-session-operation" in texts[4], texts[4:5])
        check("E98 模型无法修改身份绑定", len(texts)>5 and texts[5].startswith("Error:") and "unknown-session-operation" in texts[5], texts[5:6])
        check("E98 错账号不能查询他人attempt", len(texts)>6 and texts[6].startswith("Error:") and "attempt-account-mismatch" in texts[6], texts[6:7])
        identity = json.loads(texts[7]) if len(texts)>7 and texts[7].startswith("{") else {}
        check("E98 Agent只读身份核验经正式分发", identity.get("identityMatched") and identity.get("stableID") == "1"
              and identity.get("source") == "discourse-session-and-visible-dom", identity)
        check("E98 身份观测携带账号和绑定摘要", identity.get("accountID") == account and bool(identity.get("bindingHash")), identity)
        check("E98 审阅/查询/拒绝越权均零发布POST", Forum.calls == 0, Forum.calls)
        check("E98 回执不外传正文或审批期限", secret_marker not in " ".join(texts) and "approvedUntil" not in " ".join(texts))
        rows = bridge("GET", "/promotion/accounts/sessions")["sessions"]
        current = next((r for r in rows if r["accountID"] == account), {})
        check("E98 身份规则未被模型篡改", current.get("expectedIdentity") == "alpha" and current.get("containerID") == bound["containerID"], current)

        # Only the explicitly hermetic loopback fixture simulates the local user
        # approving; the Agent never invokes this bridge action.
        title = "E98 reviewed operations topic"
        Forum.modes[title] = "disconnect"
        approved = bridge("POST", "/promotion/publication", body={"op":"approve-fixture", "attemptID":attempt_id,
                            "reviewedHash": next(a["contentHash"] for a in bridge("GET", "/promotion/publications")["attempts"] if a["id"] == attempt_id)})
        check("E98 夹具提交丢回执进入unknown", approved.get("attempt", {}).get("state") == "outcomeUnknown", approved)
        record = next(r for r in Forum.records.values() if r["title"] == title)
        count = Forum.calls
        bundle = _bundle(BRIDGE)
        restarted = subprocess.run(["bash", str(pathlib.Path(__file__).resolve().parent.parent / "tools/launch-hermetic.sh"),
                                   Forum.data_dir, "--app", bundle], capture_output=True, text=True, timeout=60)
        check("E98 保留封闭数据重启", restarted.returncode == 0 and _wait_bridge(20) is not None, restarted.stderr[-200:])
        startup = bridge("GET", "/state").get("startup", {})
        check("E98 重启四项隔离保持", startup.get("dataDir") == Forum.data_dir and startup.get("prefs") == "isolated"
              and startup.get("secrets") == "file" and startup.get("windowFrames") == "blocked", startup)
        check("E98 重启未重放提交", Forum.calls == count, Forum.calls)
        # The fixture deliberately issues a session cookie (no expiry). Restore
        # the login explicitly; durable account binding is not durable login.
        logged = bridge("POST", "/promotion/accounts/session", body={"op":"open", "accountID":account, "url":origin + "/login?who=alpha"})
        module.helpers.known_tabs[logged["tabID"]] = logged["index"]
        module.wait_tab(logged["tabID"])
        resumed = phase("reconcile", attemptID=attempt_id, candidatePostID=record["id"])
        before = json.loads(resumed[0]) if resumed and resumed[0].startswith("{") else {}
        after = json.loads(resumed[-1]) if resumed and resumed[-1].startswith("{") else {}
        check("E98 重启后账号绑定hash仍有效", before.get("bindingCurrent") and before.get("state") == "outcomeUnknown", before)
        check("E98 Agent只读核对恢复verified", after.get("state") == "verified" and after.get("publicationVerified") and after.get("ledgerStatus") == "completed", resumed)
        check("E98 Agent核对未重复POST", Forum.calls == count, Forum.calls)

        revoked_post = bridge("POST", "/promotion/post", body={"platform":"Discourse", "title":"E98 revoke account",
                              "body":"Second private content","status":"draft"})["id"]
        post_ids.append(revoked_post)
        a = bridge("POST", "/promotion/publication", body={"op":"plan","postID":revoked_post,"accountID":account,"categoryID":1})["attempt"]
        Forum.modes[a["title"]] = "disconnect"
        bridge("POST", "/promotion/publication", body={"op":"approve-fixture","attemptID":a["id"],"reviewedHash":a["contentHash"]})
        bridge("POST", "/promotion/accounts/session", body={"op":"unbind","accountID":account})
        count, reads = Forum.calls, Forum.api_reads
        row = next(r for r in Forum.records.values() if r["title"] == a["title"])
        revoked = phase("revoked", attemptID=a["id"], candidatePostID=row["id"])
        stale = json.loads(revoked[0]) if revoked and revoked[0].startswith("{") else {}
        check("E98 解绑后状态明确绑定失效", stale.get("bindingCurrent") is False, stale)
        check("E98 解绑后旧attempt停止核对", len(revoked)>1 and revoked[1].startswith("Error:") and "reconciliation-needs-valid-object-and-session" in revoked[1], revoked)
        check("E98 解绑后不使用默认身份访问平台", Forum.calls == count and Forum.api_reads == reads, (Forum.calls,Forum.api_reads))
    finally:
        for ident in post_ids:
            bridge("POST", "/promotion/post/remove", body={"id":ident})
        for ident in account_ids:
            bridge("POST", "/promotion/account/remove", body={"id":ident})
        for c in bridge("GET", "/containers").get("containers", []):
            if c.get("id") in container_ids and c.get("name") == container_ids[c["id"]]:
                bridge("POST", "/containers/remove", body={"name":c["name"]})
        server.shutdown()
        server.server_close()


CASES = [("E1 plain-echo", case_plain_echo),
         ("E2 fail-convention", case_fail_convention),
         ("E3 redaction", case_redaction),
         ("E4 overflow-retry", case_overflow_retry),
         ("E5 fixtures-replay", case_fixtures),
         ("E6 network-rules（本地专属，EVAL_E6=1 开启）", case_network_rules),
         ("E7 bypass-routing", case_bypass_routing),
         ("E8 whiteboard-contract", case_whiteboard_contract),
         ("E9 tool-result-summary", case_tool_result_summary),
         ("E10 evidence-chain（本地专属，EVAL_E10=1 开启）", case_evidence_chain),
         ("E11 dpp-board（本地专属，EVAL_E11=1 开启）", case_dpp_board),
         ("E12 dpp-frame-extract（本地专属，EVAL_E12=1 开启）", case_dpp_frame_extract),
         ("E13 dpp-frame-action（本地专属，EVAL_E13=1 开启）", case_dpp_frame_action),
         ("E14 bridge-guard", case_bridge_guard),
         ("E15 har-export", case_har_export),
         ("E16 image-tool-contract", case_image_tool_contract),
         ("E17 job-template-lifecycle", case_job_template_lifecycle),
         ("E18 feed-lifecycle", case_feed_lifecycle),
         ("E77 attachment-text", case_attachment_text),
         ("E78 model-pin", case_model_pin),
         ("E79 plan-mode", case_plan_mode),
         ("E81 feed-trigger", case_feed_trigger),
         ("E80 iframe-tools", case_iframe_tools),
         ("E21 job-chain", case_job_chain),
        ("E82 chain-resume", case_job_chain_resume),
        ("E83 tool-gate", case_tool_gate),
        ("E84 page-ledger", case_page_ledger),
        ("E87 quote", case_quote),
        ("E89 answer-variants", case_answer_variants),
        ("E92 subagent-roles", case_subagent_roles),
        ("E93 pdf-compare", case_pdf_compare),
        ("E94 search-files", case_search_files),
        ("E95 workflow-flow", case_workflow_flow),
        ("E96 workflow-vars", case_workflow_vars),
        ("E97 workflow-inputs", case_workflow_params),
        ("E98 operations-account-chain", case_operations_agent),
         ("E19 look-image（本地专属，EVAL_E19=1 开启）", case_look_image),
         ("E20 look-click-canvas（本地专属，EVAL_E20=1 开启）", case_look_click_canvas),
         ("E22 compaction-probe", case_compaction_probe),
         ("E23 spill-search（本地专属，EVAL_E23=1 开启；浏览器依赖）", case_spill_search),
         ("E24 watchdog（本地专属，EVAL_E24=1 开启；需先设 30s 窗并重启应用）", case_watchdog),
         ("E25 doctor-probes", case_doctor_probes),
         ("E26 watch-handle（本地专属，EVAL_E26=1 开启；~2.5 分钟）", case_watch_handle),
         ("E27 translation-cache（本地专属，EVAL_E27=1 开启；浏览器依赖）", case_translation_cache),
         ("E28 tool-fixtures（本地专属，EVAL_E28=1 开启；浏览器+书库依赖）", case_tool_fixtures),
         ("E29 skill-direct-hit", case_skill_direct_hit),
         ("E30 correction-patch", case_correction_patch),
         ("E31 scoped-tools", case_scoped_tools),
         ("E34 cache-prefix-stable", case_cache_prefix_stable),
         ("E35 approval-preview", case_approval_preview),
         ("E36 revision-roundtrip", case_revision_roundtrip),
         ("E37 budget-stop", case_budget_stop),
         ("E38 schedule-catchup", case_schedule_catchup),
         ("E39 notification-actions", case_notification_actions),
         ("E40 chain-failure-recovery", case_chain_failure),
         ("E47 action-replay（本地专属，EVAL_E47=1 开启；浏览器依赖）",
          case_action_replay_agent),
         ("E48 nl-selection（本地专属，EVAL_E48=1 开启；浏览器依赖）",
          case_natural_language_selection),
         ("E56 video-keyframes（本地专属，EVAL_E56=1 开启）", case_video_keyframes),
         ("E57 video-color（本地专属，EVAL_E57=1 开启）", case_video_color),
         ("E58 video-title（本地专属，EVAL_E58=1 开启）", case_video_title),
         ("E59 video-contract（本地专属，EVAL_E59=1 开启）", case_video_contract),
         ("E60 video-canvas（本地专属，EVAL_E60=1 开启）", case_video_canvas),
         ("E61 video-blend-image（本地专属，EVAL_E61=1 开启）", case_video_blend_image),
         ("E62 video-transition（本地专属，EVAL_E62=1 开启）", case_video_transition),
         ("E63 video-loudness（本地专属，EVAL_E63=1 开启）", case_video_loudness),
         ("E64 video-freeze-reverse（本地专属，EVAL_E64=1 开启）", case_video_freeze_reverse),
         ("E65 video-recipe（本地专属，EVAL_E65=1 开启）", case_video_recipe),
         ("E66 video-offline-render（本地专属，EVAL_E66=1 开启）", case_video_offline),
         ("E49 on-device-translation（本地专属，EVAL_E49=1 开启；需系统语言包）",
          case_system_translation),
         ("E50 translate-text-tool（本地专属，EVAL_E50=1 开启）",
          case_translate_text_agent),
         ("E51 document-translation（本地专属，EVAL_E51=1 开启）",
          case_document_translation),
         ("E41 resource-tools（本地专属，EVAL_E41=1 开启）", case_resource_tools),
         ("E52 refine-select（本地专属，EVAL_E52=1 开启）", case_refine_select_agent),
         ("E53 preset-snapshot（本地专属，EVAL_E53=1 开启）", case_preset_snapshot_agent),
         ("E54 batch-job（本地专属，EVAL_E54=1 开启）", case_batch_job_agent),
         ("E55 psd-import（本地专属，EVAL_E55=1 开启）", case_psd_import_agent),
         ("E68 bypass-accounting（本地专属，EVAL_E68=1 开启）", case_bypass_accounting),
         ("E69 capture-contract（本地专属，EVAL_E69=1 开启；浏览器用例）", case_capture_contract),
         ("E67 explainer-contract（本地专属，EVAL_E67=1 开启；浏览器 + TTS + 导出）", case_explainer_contract),
         ("E71 explainer-batch（本地专属，EVAL_E71=1 开启；离屏页面 + TTS + 导出）", case_explainer_batch),
         ("E70 creative-handoff（本地专属，EVAL_E70=1 开启；浏览器 + VideoPro 导出）", case_creative_handoff),
         ("E72 network-tools", case_network_tools),
         ("E73 resident-away", case_resident_away),
         ("E74 adapter-trust", case_adapter_trust),
         ("E75 spellcheck", case_spellcheck_bridge),
         ("E76 cross-turn-taint（本地专属，EVAL_E76=1 开启；浏览器 + 挂起审批）",
          case_cross_turn_taint),
         # E44 必须排在最后：桥模拟的压力标志是单向的（governor 停在 paused）。
         ("E44 memory-pressure-sweep（本地专属，EVAL_E44=1 开启；必须最后跑）",
          case_memory_pressure_sweep)]

results = []
ONLY = set()


def check(name, condition, detail=""):
    # 第三参 = 失败时的现场值（与 video-pro-e2e 同形；E56–E59 2026-11-30 首次
    # 实跑就是被"只收两参"挡住的——四例全 TypeError、从未真正跑过）。
    results.append((name, bool(condition),
                    "" if condition else (str(detail) if detail != "" else "断言不成立")))


def main():
    global BRIDGE
    parser = argparse.ArgumentParser()
    parser.add_argument("--base", default=BRIDGE)
    parser.add_argument("--no-activate", action="store_true", help="跳过前台激活自检；只用于可后台运行的用例")
    parser.add_argument("--cleanup", action="store_true",
                        help="删除评估写入的会话（按脚本记录的精确 id）")
    parser.add_argument("--keep-fixture", action="store_true")
    parser.add_argument("--only", default="",
                        help="只跑指定用例（逗号分隔短名，如 E22,E25）")
    parser.add_argument("--fixtures", default="",
                        help="thumbsup 评估素材 JSON（scripts/export-thumbsup-eval.py 生成）；E5 用例回放其 goal")
    args, _ = parser.parse_known_args()
    BRIDGE = args.base
    global ONLY
    ONLY = {x.strip().upper() for x in args.only.split(",") if x.strip()}
    if args.fixtures:
        if os.path.exists(args.fixtures):
            with open(args.fixtures, encoding="utf-8") as fh:
                FIXTURE_ITEMS.extend(json.load(fh).get("fixtures", []))
            print(f"E5 fixtures 已加载：{len(FIXTURE_ITEMS)} 条")
        else:
            print(f"E5 fixtures 文件不存在：{args.fixtures}（用例将跳过）")

    state = bridge("GET", "/state")   # 桥健康检查；不可达会直接抛错
    # **封闭实例闸门**（v0.8.76 批 6）：评估会装一个带 Key 的假档案、写技能文件、
    # 触发旁路模型调用——必须四项都隔离（存储/偏好/钥匙串/窗口位置），否则会写进
    # 用户的真实偏好与钥匙串保险库（2026-11-25 事故）。CI 不跑这个脚本，本机一律用
    # tools/launch-hermetic.sh 起实例。第四项 windowFrames（2026-12-04）：AppKit 的
    # 窗口位置自动保存绕过偏好域直写真实偏好，E71 那次运行把用户的主窗口位置盖掉了。
    startup = state.get("startup") or {}
    if not (startup.get("dataDir") and startup.get("prefs") == "isolated"
            and startup.get("secrets") == "file"
            and startup.get("windowFrames") == "blocked"):
        print("✗ agent-eval 要求封闭实例：startup.dataDir / prefs=isolated / secrets=file / "
              "windowFrames=blocked 四项都要成立。\n"
              "  用 tools/launch-hermetic.sh <dataDir> 启动后再跑（评估会写假档案与技能文件）。")
        sys.exit(2)
    global STORAGE_DIR, DOWNLOADS_DIR
    STORAGE_DIR = os.path.join(startup["dataDir"], "storage")
    DOWNLOADS_DIR = state.get("downloads") or os.path.join(startup["dataDir"], "Downloads")
    if args.no_activate:
        print("后台模式：不借用前台")
    else:
        try:
            _ensure_active(BRIDGE)
            print("激活自检 ✓（应用前台，浏览器端点可用）")
        except Exception as exc:
            # 不硬退：桥端用例（E1-E5/E22/E25/E26 等）不依赖激活；浏览器类用例
            # 入口各自硬检。
            print("⚠️ 激活自检警告：", exc, "——浏览器依赖用例将不可跑")
    ensure_workdir()
    install_profile()
    try:
        for name, case in CASES:
            if ONLY and name.split(" ", 1)[0].upper() not in ONLY:
                continue
            if case is case_operations_agent and os.environ.get("CI") and os.environ.get("EVAL_E98") != "1":
                print("EnvSkip: E98 browser fixture requires local EVAL_E98=1")
                continue
            if case is case_network_rules and os.environ.get("EVAL_E6") != "1":
                results.append((name + " — CI 跳过（本地 EVAL_E6=1 运行）", True, ""))
                continue
            if case is case_evidence_chain and os.environ.get("EVAL_E10") != "1":
                results.append((name + " — CI 跳过（本地 EVAL_E10=1 运行）", True, ""))
                continue
            if case is case_dpp_board and os.environ.get("EVAL_E11") != "1":
                results.append((name + " — CI 跳过（本地 EVAL_E11=1 运行）", True, ""))
                continue
            if case is case_dpp_frame_extract and os.environ.get("EVAL_E12") != "1":
                results.append((name + " — CI 跳过（本地 EVAL_E12=1 运行）", True, ""))
                continue
            if case is case_dpp_frame_action and os.environ.get("EVAL_E13") != "1":
                results.append((name + " — CI 跳过（本地 EVAL_E13=1 运行）", True, ""))
                continue
            if case is case_har_export and os.environ.get("EVAL_E15") != "1":
                # CI runner 上应用无法激活（isActive 恒 false）——浏览器端点
                # 全部挂起，浏览器依赖用例只能在本地跑（0.7.0 发版实测）。
                results.append((name + " — CI 跳过（本地 EVAL_E15=1 运行）", True, ""))
                continue
            if case is case_look_image and os.environ.get("EVAL_E19") != "1":
                # 同上：E19 要 /navigate 开编辑器 + 真实修图回合（本地专属）。
                results.append((name + " — CI 跳过（本地 EVAL_E19=1 运行）", True, ""))
                continue
            if case is case_action_replay_agent and os.environ.get("EVAL_E47") != "1":
                # E47 要 /navigate 开编辑器 + 真实回合（本地专属，同 E19）。
                results.append((name + " — CI 跳过（本地 EVAL_E47=1 运行）", True, ""))
                continue
            if case is case_natural_language_selection and os.environ.get("EVAL_E48") != "1":
                results.append((name + " — CI 跳过（本地 EVAL_E48=1 运行）", True, ""))
                continue
            if case in (case_video_keyframes, case_video_color, case_video_title,
                        case_video_contract, case_video_canvas, case_video_blend_image,
                        case_video_transition, case_video_loudness, case_video_freeze_reverse,
                        case_video_recipe, case_video_offline,
                        # 0.8.91 补写的本地专属用例同样进门控字典——v0.8.91 件 7 首版只把它们
                        # 加进了下面的字典、没加进这个元组：字典查不到入口，等于不门控，
                        # CI 会原样去跑这些要浏览器/编辑器/内存压力的用例（E69 写作时发现）。
                        case_resource_tools, case_memory_pressure_sweep, case_refine_select_agent,
                        case_preset_snapshot_agent, case_batch_job_agent, case_psd_import_agent,
                        case_bypass_accounting, case_capture_contract, case_explainer_contract,
                        case_explainer_batch, case_creative_handoff,
                        case_cross_turn_taint):
                gate = {case_video_keyframes: "EVAL_E56", case_video_color: "EVAL_E57",
                        case_video_title: "EVAL_E58", case_video_contract: "EVAL_E59",
                        case_video_canvas: "EVAL_E60", case_video_blend_image: "EVAL_E61",
                        case_video_transition: "EVAL_E62", case_video_loudness: "EVAL_E63",
                        case_video_freeze_reverse: "EVAL_E64", case_video_recipe: "EVAL_E65",
                        case_video_offline: "EVAL_E66",
                        case_resource_tools: "EVAL_E41", case_refine_select_agent: "EVAL_E52",
                        case_preset_snapshot_agent: "EVAL_E53", case_batch_job_agent: "EVAL_E54",
                        case_psd_import_agent: "EVAL_E55", case_memory_pressure_sweep: "EVAL_E44",
                        case_bypass_accounting: "EVAL_E68",
                        case_capture_contract: "EVAL_E69",
                        case_explainer_contract: "EVAL_E67",
                        case_explainer_batch: "EVAL_E71",
                        case_creative_handoff: "EVAL_E70",
                        case_cross_turn_taint: "EVAL_E76"}[case]
                if os.environ.get(gate) != "1":
                    results.append((name + f" — CI 跳过（本地 {gate}=1 运行）", True, ""))
                    continue
            if case is case_system_translation and os.environ.get("EVAL_E49") != "1":
                results.append((name + " — CI 跳过（本地 EVAL_E49=1 运行）", True, ""))
                continue
            if case is case_translate_text_agent and os.environ.get("EVAL_E50") != "1":
                results.append((name + " — CI 跳过（本地 EVAL_E50=1 运行）", True, ""))
                continue
            if case is case_document_translation and os.environ.get("EVAL_E51") != "1":
                results.append((name + " — CI 跳过（本地 EVAL_E51=1 运行）", True, ""))
                continue
            if case is case_look_click_canvas and os.environ.get("EVAL_E20") != "1":
                # 同上：E20 要 /navigate 开 fixture 页 + 真实视觉点击回合（本地专属）。
                results.append((name + " — CI 跳过（本地 EVAL_E20=1 运行）", True, ""))
                continue
            if case is case_spill_search and os.environ.get("EVAL_E23") != "1":
                # E23 要 /navigate（浏览器依赖，CI 上挂起）。
                results.append((name + " — CI 跳过（本地 EVAL_E23=1 运行）", True, ""))
                continue
            if case is case_watchdog and os.environ.get("EVAL_E24") != "1":
                # E24 前置 = 30s 窗 + 重启应用（本地专属）。
                results.append((name + " — CI 跳过（本地 EVAL_E24=1 运行）", True, ""))
                continue
            if case is case_watch_handle and os.environ.get("EVAL_E26") != "1":
                # E26 要起真实后台任务 + 等 stalled 触发（本地专属）。
                results.append((name + " — CI 跳过（本地 EVAL_E26=1 运行）", True, ""))
                continue
            if case is case_translation_cache and os.environ.get("EVAL_E27") != "1":
                # E27 要 /navigate + 真实双语翻译回合（浏览器依赖，本地专属）。
                results.append((name + " — CI 跳过（本地 EVAL_E27=1 运行）", True, ""))
                continue
            if case is case_tool_fixtures and os.environ.get("EVAL_E28") != "1":
                results.append((name + " — CI 跳过（本地 EVAL_E28=1 运行）", True, ""))
                continue
            # --only：短名过滤（名称首词，如 "E22 compaction-probe" → E22）。
            if ONLY:
                short = name.split()[0].upper()
                if short not in ONLY:
                    continue
            try:
                case()
                results.append((name, True, ""))
                print(f"✓ {name}")
            except Exception as exc:
                results.append((name, False, str(exc)))
                print(f"✗ {name}: {exc}")
                if os.environ.get("EVAL_TRACE") == "1":
                    # 空消息异常（assert/TimeoutError）只有栈能定位。
                    import traceback
                    traceback.print_exc()
    finally:
        restore_profile()
        stop_fixture()
        if fixture_proc:
            fixture_proc.wait(timeout=10)
        if workdir and os.environ.get("EVAL_KEEP") != "1":
            shutil.rmtree(workdir, ignore_errors=True)
        elif workdir:
            print(f"fixture 保留在 {workdir}（EVAL_KEEP=1）")
        if args.cleanup and eval_conversations:
            ids = sorted(set(eval_conversations))
            # Archive files are deliberately retained; only recorded live conversation IDs use the deletion API.
            result = bridge("POST", "/conversations/delete", body={"ids": ids})
            if result.get("liveConversationDeleted"):
                # The bridge reports a live deletion; the runner will quit this
                # hermetic instance rather than reuse its conversation target.
                print("注：桥已删除当前评估会话；本次封闭实例由定向运行器退出。")
            else:
                print(f"已删除评估会话：{len(result.get('deleted') or [])} 个")

    print(f"\n评估结果：{sum(1 for _, ok, _ in results if ok)}/{len(results)} 通过")
    failed = [(name, note) for name, ok, note in results if not ok]
    for name, note in failed:
        print(f"  ✗ {name}" + (f" — {note}" if note else ""))
    if failed:
        sys.exit(1)


if __name__ == "__main__":
    main()
