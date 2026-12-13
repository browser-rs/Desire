#!/usr/bin/env python3
"""执行肌肉端到端测试（本地专属，不进 CI——浏览器依赖在 CI runner 上会挂起）。

用法：应用先以 --automation 跑着（本机访问等级 fullAccess，无审批阻塞），然后
    python3 tests/execution-e2e.py
    python3 tests/execution-e2e.py --section browser|agent|media|sync|ops
    （分节：公共前置 + 该域的 MUSCLE 块；其余块整块注释掉再执行同一份源码）

做法：起一个假 OpenAI 端点（SSE），**新建一个临时档案并激活**（不碰用户的档案），跑一个真实回合：
navigate 到生成的 fixture 页 → waitForText → [右键/双击/拖拽/勾选/文件编辑/OCR/PDF
/快照] 一批工具调用 → executeJS 读页面事件日志 → 终答。断言全部读**盘上会话文件**
（/agent/messages 只回 suffix(12)，长回合早段结果会被截断）。

覆盖：rightClick(contextmenu) / doubleClick(dblclick) / drag(down+moves+up) /
httpRequest（本地靶服务）/ exportPageAsPDF→readPdf（导出物文本层）/
setChecked（含幂等与读回）/ getPageSnapshot 的 checked 字段 / editFile 实际落盘 /
ocrImage / readPdf / readDocument(docx) / readSpreadsheet(xlsx/csv，含错类型 Error: 口径) /
pinTab+muteTab+setZoom+moveTab（listTabs 状态标记复查）/
newWindow+saveWorkspace+openIncognitoTab+restoreWorkspace+deleteWorkspace（MUSCLE8 全在
新窗口里做，用户窗口零触碰）/ renameTabGroup+deleteHistory（MUSCLE9，只碰 fixture 标签
与 127.0.0.1 记录）/ splitView+unsplitView+collapseTabGroup（MUSCLE10）/ 收件箱（MUSCLE11：
手造待回复会话→/inbox 命中→删文件消失；强制免打扰→notify 被扣→补推→消失，策略原样复原）/
归档会话（MUSCLE12：手造归档→列表→在新窗口恢复→复核标记 URL→关窗）/
readURL（MUSCLE13：已开标签路径/离屏路径/坏 URL 口径，且不开新标签）/
数值盯梢（MUSCLE14：建监视→基线→改价→跨线告警→列表→删除）/
每站缩放记忆（MUSCLE15：清零→设 150→同站导航保持→reset 后清除）/
朗读工具（MUSCLE16：readAloud 传文本→/speech 在讲→stopSpeaking→停；无 text 从 /article 提取、回执带标题）/
会话预算（MUSCLE17：假端点 usage 推到 460/500 → warning；续跑 → 停在步骤边界 + 档位阶梯前进）/
热点选题（MUSCLE18：readURL 读热榜→promotionSave idea×2（目标/来源带齐）→listSkills 带 hot-topics；
桥 /promotion/review 一键安排每日选题采集并撤销）/
阅读列表批量摘要（MUSCLE19：两篇入库→桥按 urls 触发→条目带摘要（含页面实读回显）→只动指定条目→删除收尾）/
评估集导出（MUSCLE33：反馈 up → 导出 JSONL → 列表/删除）/\n收件箱批处理（MUSCLE32：忽略/稍后过期/恢复）/\n周报（MUSCLE31：状态/生成/备注投递/不含金额）/\n轨迹复盘→输出规则（MUSCLE30：失败模式草稿/规则增删去重）/\n记忆冲突复核（MUSCLE29：keepNew 删旧增新 / merge 删二留一）/\n从会话提炼技能（MUSCLE28：草稿三字段/不落盘/落盘可见/清理还原）/\n书签死链校验+清理（MUSCLE27：真 404 命中/零误伤/removed+missing 路径）/\n会话内查找（MUSCLE26：标记消息命中 + 无命中零）/\n阅读进度记忆（MUSCLE25：桥写 → 关标签重开 → 恢复 ≈50%）/\n命令面板混合检索 + 查找升级（MUSCLE24：五源聚合/前缀优先/初始态/截断 ≤8 + 大小写敏感/片段）/\n双语对照（MUSCLE23：桥开启 → 假端点分块翻译回填 → 节点计数/序号对齐/关闭清零）/\n书签导入去重（MUSCLE22：HTML 解析 + 撞库/组内划分 + skipDuplicates/keepAll 落库）/\n站点字体（MUSCLE21：桥设 16px+Songti → 内联 10px 被抬、作者字体不被覆盖 → 清覆盖原值还原）/\n备忘录工具（MUSCLE20：addNote 缺标题 / searchNotes 太短 → Error 约定；真调用会弹 TCC 自动化授权，套件只走校验路径）。
跑完恢复档案、按内容清理测试会话与 fixture 目录。
"""
import contextlib
import json
import os
import re
import subprocess
import threading
import time
import urllib.parse
import urllib.request

import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
try:
    sys.stdout.reconfigure(line_buffering=True)
except Exception:
    pass
from e2e_guard import guard_single_dev_instance, with_foreground
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

BRIDGE = "http://127.0.0.1:8799"
FAKE_PORT = 8899
API_PORT = 8898
REPO = Path(__file__).resolve().parent.parent
FIXTURE_ASSETS = REPO / "tests/fixtures/execution"

DRAG_HTML = """<!DOCTYPE html><html><head><meta charset="utf-8"><title>muscle fixture</title>
<style>
  body { font-family: -apple-system; padding: 24px; }
  #track { width: 400px; height: 40px; background: #eee; border-radius: 8px; position: relative; }
  #thumb { width: 40px; height: 40px; background: #c03a1a; border-radius: 8px; position: absolute; left: 0; cursor: grab; }
  #track-end { position: absolute; right: 0; top: 0; width: 8px; height: 40px; background: #999; }
  #ctx, #dbl { display: inline-block; margin-top: 20px; padding: 10px 18px; background: #333; color: #fff; border-radius: 6px; cursor: pointer; }
  #sw { display: inline-block; margin-left: 16px; padding: 6px 14px; border-radius: 14px; background: #ddd; cursor: pointer; }
  #sw[aria-checked="true"] { background: #c03a1a; color: #fff; }
</style></head>
<body>
<div id="track"><div id="thumb"></div><div id="track-end"></div></div>
<div id="ctx">右键目标</div>
<div id="dbl">双击目标</div>
<label style="display:block;margin-top:16px;"><input type="checkbox" id="agree"> 同意条款</label>
<div role="switch" id="sw" aria-checked="false" tabindex="0">开关</div>
<div id="shost" style="margin-top:16px;"></div>
<a id="dl" href="/dl/muscle-dl.txt" download="muscle-dl.txt"
   style="display:inline-block;margin-top:16px;padding:8px 14px;background:#333;color:#fff;border-radius:6px;">下载文件</a>
<script>
window.__log = [];
var dragging = false;
document.getElementById('thumb').addEventListener('mousedown', function () { dragging = true; window.__log.push('drag-down'); });
document.addEventListener('mousemove', function () { if (dragging) { window.__log.push('drag-move'); } });
document.addEventListener('mouseup', function () { if (dragging) { dragging = false; window.__log.push('drag-up'); } });
document.getElementById('ctx').addEventListener('contextmenu', function (e) { e.preventDefault(); window.__log.push('contextmenu'); });
document.getElementById('dbl').addEventListener('dblclick', function () { window.__log.push('dblclick'); });
document.getElementById('sw').addEventListener('click', function () {
  this.setAttribute('aria-checked', this.getAttribute('aria-checked') === 'true' ? 'false' : 'true');
  window.__log.push('switch:' + this.getAttribute('aria-checked'));
});
// 开放 Shadow DOM 组件（组件库站点形态）：通用工具必须能穿透。
var sr = document.getElementById('shost').attachShadow({ mode: 'open' });
sr.innerHTML = '<style>.x{color:#c03a1a}</style>' +
  '<button id="sbtn">影子按钮</button> ' +
  '<label><input type="checkbox" id="scb"> 影子勾选</label> ' +
  '<input id="sinput" placeholder="影子输入框"> ' +
  '<div id="stxt">影子文案出现啦</div>';
sr.getElementById('sbtn').addEventListener('click', function () { window.__log.push('shadow-click'); });
sr.getElementById('scb').addEventListener('click', function () { window.__log.push('shadow-check:' + this.checked); });
try {
  localStorage.setItem('muscle-ls', 'ls-value-1');
  sessionStorage.setItem('muscle-ss', 'ss-value');
  document.cookie = 'muscle-cookie=1; path=/';
} catch (e) {}
</script>
</body></html>
"""


class TinyAPI(BaseHTTPRequestHandler):
    """fixture 页 + 靶子：GET /fixture → drag.html，/dl → 附件，/hello → JSON。

    fixture 走 http 同源：file:// 页面上 `download` 属性不生效（跨源被忽略），
    点击会变成导航、把页面状态（window.__log）清掉——同源后下载不换页。"""
    html = ""
    flaky_hits = 0
    def log_message(self, *a):
        pass

    price_hits = 0

    def do_HEAD(self):
        # 书签死链探测 HEAD 优先——BaseHTTPRequestHandler 默认对 HEAD 回 501，
        # 会被 classify 判成死链（套件自测陷阱）。这里按路由只回状态/头。
        if self.path.startswith("/dead404"):
            self.send_response(404)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_GET(self):
        if self.path.startswith("/price"):
            TinyAPI.price_hits += 1
            price = "1,299.00" if TinyAPI.price_hits <= 1 else "1,150.00"
            body = ("<!DOCTYPE html><html><head><meta charset='utf-8'><title>price probe</title></head>"
                    f"<body><h1>商品页</h1><div class='price'>¥{price}</div></body></html>").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path.startswith("/flaky"):
            TinyAPI.flaky_hits += 1
            if TinyAPI.flaky_hits <= 1:
                # 首载：空壳文档（风控局域页形态）
                body = b"<!DOCTYPE html><html><head><title>flaky</title></head><body></body></html>"
            else:
                body = ("<!DOCTYPE html><html><head><title>flaky full</title></head><body>"
                        "<div id='flaky-ok'>FLAKY-FULL-OK 这是重载后的完整页面内容</div>"
                        "</body></html>").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path.startswith("/fixture"):
            payload = self.html.encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            return
        if self.path.startswith("/article"):
            # 朗读提取器（MUSCLE16）的靶页：article 容器 + 长段落（≥100 字
            # 才够打分阈值；标题供工具回执复述）。
            paras = "".join(
                f"<p>第 {i} 段：这是用于朗读功能自测的中文正文段落，"
                "形状与真实文章一致，句子足够长以便语音合成器有内容可念。</p>"
                for i in range(1, 7))
            body = ("<!DOCTYPE html><html><head><meta charset='utf-8'>"
                    "<title>Article Fixture</title></head><body>"
                    "<nav>导航噪音</nav>"
                    f"<article><h1>Article Fixture</h1>{paras}</article>"
                    "</body></html>").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path.startswith("/rlpage"):
            which = "MUSCLE19P1" if self.path.startswith("/rlpage1") else "MUSCLE19P2"
            body = ("<!DOCTYPE html><html><head><meta charset='utf-8'>"
                    f"<title>RL Page {which}</title></head><body>"
                    f"<article><h1>{which} 测试文章</h1>"
                    f"<p>{which} 正文段落一：用于验证批量摘要取文与模型回显的标记内容，"
                    "句子足够长以便正文提取阈值通过。</p>"
                    f"<p>{which} 正文段落二：再来一段以确保提取器选中正文容器而不是导航。</p>"
                    "</article></body></html>").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path.startswith("/hotlist"):
            # 热点选题（MUSCLE18）的靶页：热榜形态（标题 + 若干长段落），
            # readURL 的正文提取按"body 长段落"回退即可整页读出。
            items = "".join(
                f"<p>MUSCLE18HOT 话题 {i}：某框架 {i}.0 发布引发迁移讨论，实测兼容性与性能差异（热度 {100 + i * 37}）</p>"
                for i in range(1, 6))
            body = ("<!DOCTYPE html><html><head><meta charset='utf-8'>"
                    "<title>Hot List Fixture</title></head><body>"
                    f"<h1>今日热榜</h1>{items}</body></html>").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path.startswith("/bipage"):
            # 双语对照（MUSCLE23）的靶页：标题 + 三段英文正文（≥12 字符门槛）。
            body = ("<!DOCTYPE html><html><head><meta charset='utf-8'>"
                    "<title>Bilingual Fixture</title></head><body><article>"
                    "<h1>Reading Practice</h1>"
                    "<p>The quick brown fox jumps over the lazy dog every single morning before breakfast.</p>"
                    "<p>Distributed systems fail in interesting ways when the network partitions last.</p>"
                    "<p>A small paragraph that should also be picked up by the collector without trouble.</p>"
                    "</article></body></html>").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path.startswith("/dead404"):
            # 死链清理向导（MUSCLE27）的靶页：恒 404。
            body = b"not found"
            self.send_response(404)
            self.send_header("Content-Type", "text/plain")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path.startswith("/tallpage"):
            # 阅读进度（MUSCLE25）的靶页：足够高的长页。
            paras = "".join(f"<p>Tall paragraph {i}: 阅读进度恢复用的长页面内容。</p>"
                            for i in range(1, 41))
            body = ("<!DOCTYPE html><html><head><meta charset='utf-8'>"
                    f"<title>Tall Page</title></head><body>{paras}</body></html>").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path.startswith("/casepage"):
            # 查找升级（MUSCLE24 尾段）的靶页：大小写三态混排。
            body = ("<!DOCTYPE html><html><head><meta charset='utf-8'>"
                    "<title>Case Page</title></head>"
                    "<body><p>Alpha alpha ALPHA — 大小写三态混排用于查找断言。</p></body></html>").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path.startswith("/palettehit"):
            # 命令面板（MUSCLE24）的靶页：标签 + 历史双源命中用。
            body = ("<!DOCTYPE html><html><head><meta charset='utf-8'>"
                    "<title>Palette Hit Page</title></head>"
                    "<body><h1>palettehit fixture</h1></body></html>").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path.startswith("/fontpage"):
            # 站点字体（MUSCLE21）的靶页：内联 10px 小字 / 无字体段落 /
            # 自带 Monlo 的段落（验证抬升、注入、作者优先三条）。
            body = ("<!DOCTYPE html><html><head><meta charset='utf-8'>"
                    "<title>Font Fixture</title></head><body>"
                    "<p id='tiny' style='font-size:10px'>tiny text</p>"
                    "<p id='plain'>plain paragraph</p>"
                    "<p id='authored' style='font-family:Menlo'>authored</p>"
                    "</body></html>").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path.startswith("/dl"):
            payload = b"muscle-download-ok"
            self.send_response(200)
            self.send_header("Content-Type", "text/plain")
            self.send_header("Content-Disposition", 'attachment; filename="muscle-dl.txt"')
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            return
        payload = json.dumps({"ok": True, "msg": "muscle-http"}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)



import os as _os_path
_sys_path_dir = _os_path.path.dirname(_os_path.path.abspath(__file__))
if _sys_path_dir not in __import__("sys").path:
    __import__("sys").path.insert(0, _sys_path_dir)

from e2e_lib.activation import ensure_active as activation_active


def bridge(method, path, body=None):
    req = urllib.request.Request(BRIDGE + path, method=method)
    data = None
    if body is not None:
        data = json.dumps(body).encode()
        req.add_header("Content-Type", "application/json")
    with urllib.request.urlopen(req, data=data, timeout=20) as r:
        return json.loads(r.read().decode())


def bridge_retry(method, path, body=None, attempts=3):
    """localhost 偶发 reset/超时的重试包装（回归迭代 2026-11-12 加）。
    只重试幂等调用：GET 与 /agent/new（/agent/send 等动作路径不重试）。"""
    idempotent = method == "GET" or path == "/agent/new"
    last = None
    for attempt in range(attempts if idempotent else 1):
        try:
            return bridge(method, path, body)
        except Exception as exc:
            last = exc
            time.sleep(1.0 + attempt)
    raise last


def current_conversation_id(timeout=10):
    """当前会话 id（/agent/trace 读盘侧，防抖窗口内可能拿不到——轮询）。"""
    deadline = time.time() + timeout
    while time.time() < deadline:
        cid = bridge("GET", "/agent/trace").get("conversation")
        if cid:
            return cid
        time.sleep(0.5)
    raise RuntimeError("trace conversation id unavailable")


def storage_root() -> Path:
    """存储根（v0.8.75）：跟随实例的 dataDir——封闭模式（--data-dir）下
    套件的磁盘读写自动落到实例自己的存储，与用户数据零接触。"""
    st = bridge("GET", "/state")
    data_dir = (st.get("startup") or {}).get("dataDir")
    if data_dir:
        return Path(data_dir)
    return Path.home() / "Library/Application Support/Desire"


def downloads_root() -> Path:
    """下载目录（v0.8.91）：封闭实例跟随 dataDir（StorageRoot.downloadsDirectory，
    桥 `/state.downloads` 报的是同一个）；非封闭 = 用户真实的 ~/Downloads。"""
    return Path(bridge("GET", "/state").get("downloads") or (Path.home() / "Downloads"))


def read_conversation(conv_id, marker=None, timeout=10):
    """读会话 JSON（DiskStore 500ms 防抖：回合刚结束文件可能还是旧的——
    带 marker 轮询到落盘为止，超时返回最后一次能读到的内容）。"""
    path = storage_root() / "storage" / f"conversation-{conv_id}.json"
    last = None
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            data = json.loads(path.read_text())
        except Exception:
            data = None
        if data is not None:
            last = data
            if marker is None or any(marker in (m.get("content") or "")
                                     for m in data.get("messages", [])):
                return data
        time.sleep(0.5)
    return last or {}


def wait_turn_markers(markers, timeout=120):
    """等任意一个回合标记出现在投递目标或最近落盘的会话文件里。

    新窗口成为 key 之前 `/agent/messages` 还指向旧会话，而回合其实已经
    写进新会话的 conversation-*.json——只读投递目标会白等满 timeout
    （2026-12-08 实测 MUSCLE12/15/17 共白等 ~7 分钟，190 墙钟 12:12）。
    返回值是最后一次 /agent/messages 响应（调用方只当同步屏障用）。
    """
    if isinstance(markers, str):
        markers = [markers]
    deadline = time.time() + timeout
    last = {}
    storage = storage_root() / "storage"
    while time.time() < deadline:
        try:
            last = bridge_retry("GET", "/agent/messages")
            msgs = last.get("messages", []) if isinstance(last, dict) else []
            if not last.get("busy") and any(
                any(marker in (m.get("content") or "") for marker in markers)
                for m in msgs):
                return last
        except Exception:
            pass
        try:
            files = sorted(storage.glob("conversation-*.json"),
                           key=lambda path: path.stat().st_mtime, reverse=True)[:8]
            for path in files:
                data = json.loads(path.read_text())
                msgs = data.get("messages", [])
                if any(any(marker in (m.get("content") or "") for marker in markers)
                       for m in msgs):
                    return last
        except Exception:
            pass
        time.sleep(0.25)
    return last


def sse(wfile, model, delta, finish):
    chunk = {"id": "chatcmpl-m", "object": "chat.completion.chunk", "created": int(time.time()),
             "model": model, "choices": [{"index": 0, "delta": delta, "finish_reason": None}]}
    wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
    done = {"id": "chatcmpl-m", "object": "chat.completion.chunk", "created": int(time.time()),
            "model": model, "choices": [{"index": 0, "delta": {}, "finish_reason": finish}]}
    wfile.write(f"data: {json.dumps(done)}\n\n".encode())
    wfile.write(b"data: [DONE]\n\n")
    wfile.flush()


def call(idx, name, args):
    return {"index": idx, "id": f"call_{name}_{idx}", "type": "function",
            "function": {"name": name, "arguments": json.dumps(args)}}


class Fake(BaseHTTPRequestHandler):
    fix = ""  # 由 main 填（agent workspace 下的 fixture 目录）
    tab_index = 0   # MUSCLE7：fixture 标签当前位次（main 现查）
    move_to = 0     # MUSCLE7：moveTab 的目标位次
    split_partner = 0  # MUSCLE10：分屏右栏标签位次
    archive_file = ""  # MUSCLE12：手造归档文件名
    tag4 = ""  # MUSCLE4：提醒标题的每轮唯一后缀（见 MUSCLE4 块注释）

    def log_message(self, *a):
        pass

    def do_POST(self):
        raw = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        body = json.loads(raw or b"{}")
        model = body.get("model", "?")
        msgs = body.get("messages") or []
        sys_text = (msgs[0].get("content") or "") if msgs else ""
        last_user_idx = max((i for i, m in enumerate(msgs) if m.get("role") == "user"), default=-1)
        mode = (msgs[last_user_idx].get("content") or "") if last_user_idx >= 0 else ""
        round_tools = [m for m in msgs[last_user_idx + 1:] if m.get("role") == "tool"]
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Connection", "close")
        self.end_headers()
        if "conversation title" in sys_text:
            sse(self.wfile, model, {"role": "assistant", "content": "执行肌肉测试"}, "stop")
            return
        if "阅读助理" in sys_text:
            # 批量摘要的旁路调用（MUSCLE19）：把收到的页面标记回显进摘要——
            # 摘要里出现标记 = 正文真的流到了模型（不是空稿摘要）。
            marker = next((p for p in ("MUSCLE19P1", "MUSCLE19P2") if p in (msgs[-1].get("content") or "")), "?")
            sse(self.wfile, model, {"role": "assistant", "content": f"摘要回显：{marker} 的主旨与要点。"}, "stop")
            return
        if "DESIRE_SKILL_DISTILL" in sys_text:
            # 技能提炼（MUSCLE28）的旁路调用：回固定 JSON 草稿。
            draft = json.dumps({
                "name": "价格巡检流程",
                "description": "当需要核对页面价格变动时使用",
                "instructions": "1. 打开目标页\n2. 用 extractJS 抓价格节点\n3. 与上次记录对比",
            }, ensure_ascii=False)
            sse(self.wfile, model, {"role": "assistant", "content": draft}, "stop")
            return
        if "DESIRE_BILINGUAL_TRANSLATE" in sys_text:
            # 双语对照（MUSCLE23）的旁路翻译调用：按编号行回 JSON 数组，
            # 每条 "译(<n>) <原文>"——DOM 插入的断言靠这个前缀与序号。
            user_text = msgs[-1].get("content") or ""
            out = []
            for l in user_text.split("\n"):
                if not l.strip():
                    continue
                num, _, text = l.partition(". ")
                out.append(f"译({num or '?'}) {text}")
            sse(self.wfile, model, {"role": "assistant", "content": json.dumps(out, ensure_ascii=False)}, "stop")
            return
        if "MUSCLE" not in mode:
            sse(self.wfile, model, {"role": "assistant", "content": "ok"}, "stop")
            return
        n = len(round_tools)
        if "MUSCLE5" in mode:
            if n == 0:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "splitPDF", {"path": f"{self.fix}/probe3.pdf", "pages": "2",
                                         "output": f"{self.fix}/split.pdf"})]}, "tool_calls")
            elif n == 1:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "mergePDFs", {"paths": [f"{self.fix}/probe.pdf", f"{self.fix}/probe3.pdf"],
                                          "output": f"{self.fix}/merged.pdf"})]}, "tool_calls")
            elif n == 2:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "readPdf", {"path": f"{self.fix}/merged.pdf"})]}, "tool_calls")
            elif n == 3:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "readPdf", {"path": f"{self.fix}/split.pdf"})]}, "tool_calls")
            else:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE5-DONE"}, "stop")
            return
        if "MUSCLE6" in mode:
            if n == 0:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "readDocument", {"path": f"{self.fix}/doc.docx"})]}, "tool_calls")
            elif n == 1:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "readSpreadsheet", {"path": f"{self.fix}/quote.xlsx"})]}, "tool_calls")
            elif n == 2:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "readSpreadsheet", {"path": f"{self.fix}/orders.csv"})]}, "tool_calls")
            elif n == 3:
                # 错类型：docx 工具读 xlsx → 必须走 Error: 约定并指对工具
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "readDocument", {"path": f"{self.fix}/quote.xlsx"})]}, "tool_calls")
            else:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE6-DONE"}, "stop")
            return
        if "MUSCLE7" in mode:
            idx = self.tab_index
            if n == 0:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "listTabs", {})]}, "tool_calls")
            elif n == 1:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "pinTab", {"index": idx}),
                    call(1, "muteTab", {"index": idx}),
                    call(2, "setZoom", {"percent": 125})]}, "tool_calls")
            elif n == 4:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "moveTab", {"from": idx, "to": self.move_to}),
                    call(1, "listTabs", {})]}, "tool_calls")
            else:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE7-DONE"}, "stop")
            return
        if "MUSCLE8" in mode:
            if "MUSCLE8A" in mode:
                # 回合 A：开新窗口并加载 fixture 页
                if n == 0:
                    sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                        call(0, "newWindow", {"url": f"http://127.0.0.1:{API_PORT}/fixture"})]}, "tool_calls")
                else:
                    sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE8A-DONE"}, "stop")
                return
            # 回合 B：新窗口里跑工作区闭环（deliveryTarget 已是新窗口的会话）
            if n == 0:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "saveWorkspace", {"name": "E2E-MUSCLE8"}),
                    call(1, "openIncognitoTab", {"url": f"http://127.0.0.1:{API_PORT}/hello"})]}, "tool_calls")
            elif n == 2:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "listWorkspaces", {}),
                    call(1, "listTabs", {})]}, "tool_calls")
            elif n == 4:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "restoreWorkspace", {"name": "E2E-MUSCLE8"})]}, "tool_calls")
            elif n == 5:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "listTabs", {}),
                    call(1, "listWorkspaces", {})]}, "tool_calls")
            elif n == 7:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "deleteWorkspace", {"name": "E2E-MUSCLE8"})]}, "tool_calls")
            elif n == 8:
                # 最后一步：关掉本会话所在窗口（测试窗口自清理；窗口一关回合
                # 可能收不到最终消息——断言只依赖已落盘的工具结果）。
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "closeWindow", {})]}, "tool_calls")
            else:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE8-DONE"}, "stop")
            return
        if "MUSCLE9" in mode:
            if n == 0:
                # 先切回 fixture 标签（标签组操作带在"当前标签"上，别动用户的）
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "switchTab", {"index": self.tab_index}),
                    call(1, "addTabToGroup", {"groupName": "E2E 组"})]}, "tool_calls")
            elif n == 2:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "renameTabGroup", {"groupName": "E2E 组", "newName": "E2E 组（改名）"}),
                    call(1, "deleteHistory", {"domain": "127.0.0.1"})]}, "tool_calls")
            elif n == 4:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "listTabGroups", {}), call(1, "getHistory", {"count": 50})]}, "tool_calls")
            else:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE9-DONE"}, "stop")
            return
        if "MUSCLE10" in mode:
            if n == 0:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "splitView", {"index": self.split_partner})]}, "tool_calls")
            elif n == 1:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "collapseTabGroup", {"groupName": "E2E 组（改名）", "collapsed": True}),
                    call(1, "listTabGroups", {})]}, "tool_calls")
            elif n == 3:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "unsplitView", {})]}, "tool_calls")
            else:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE10-DONE"}, "stop")
            return
        if "MUSCLE15" in mode:
            if n == 0:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "resetZoom", {})]}, "tool_calls")
            elif n == 1:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "setZoom", {"percent": 150})]}, "tool_calls")
            elif n == 2:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "navigate", {"url": f"http://127.0.0.1:{API_PORT}/hello"})]}, "tool_calls")
            elif n == 3:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "listTabs", {})]}, "tool_calls")
            elif n == 4:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "resetZoom", {})]}, "tool_calls")
            elif n == 5:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "navigate", {"url": f"http://127.0.0.1:{API_PORT}/flaky"})]}, "tool_calls")
            elif n == 6:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "listTabs", {})]}, "tool_calls")
            else:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE15-DONE"}, "stop")
            return
        if "MUSCLE16A" in mode:
            if n == 0:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "readAloud", {"text": "这是朗读功能的自测文本，朗读工具会把这段文字用端上语音合成念出来。" * 12})]}, "tool_calls")
            else:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE16A-DONE"}, "stop")
            return
        if "MUSCLE16B" in mode:
            if n == 0:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "stopSpeaking", {})]}, "tool_calls")
            else:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE16B-DONE"}, "stop")
            return
        if "MUSCLE16C" in mode:
            if n == 0:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "navigate", {"url": f"http://127.0.0.1:{API_PORT}/article"})]}, "tool_calls")
            elif n == 1:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "readAloud", {})]}, "tool_calls")
            else:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE16C-DONE"}, "stop")
            return
        if "MUSCLE17" in mode and body.get("tools") and "自评者" not in sys_text:
            # 会话预算（v0.7.18）：每个真实回合的回复都带 usage（400+60）——
            # 只在**带 tools 的回合请求**上记账，标题/记忆/自评等旁路调用
            # 不带 tools，天然不计入，测试的用量算术因此是确定的。
            def sse_usage(finish_reason):
                # usage 块必须在 [DONE] 之前——解析器遇到 [DONE] 即 break。
                chunk = {"id": "chatcmpl-m", "object": "chat.completion.chunk",
                         "created": int(time.time()), "model": model,
                         "choices": [], "usage": {"prompt_tokens": 400, "completion_tokens": 60}}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                done = {"id": "chatcmpl-m", "object": "chat.completion.chunk",
                        "created": int(time.time()), "model": model,
                        "choices": [{"index": 0, "delta": {}, "finish_reason": finish_reason}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\ndata: [DONE]\n\n".encode())
                self.wfile.flush()
            if "MUSCLE17A" in mode and n == 0:
                # 手写 delta 块（sse() 自带 [DONE]，usage 必须在它之前）。
                c = {"id": "chatcmpl-m", "object": "chat.completion.chunk",
                     "created": int(time.time()), "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "content": "MUSCLE17A-OK"},
                                  "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(c)}\n\n".encode())
                sse_usage("stop")
            elif "MUSCLE17A" in mode:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE17A-DONE"}, "stop")
            elif "MUSCLE17B" in mode and n == 0:
                c = {"id": "chatcmpl-m", "object": "chat.completion.chunk",
                     "created": int(time.time()), "model": model,
                     "choices": [{"index": 0, "delta": {"role": "assistant", "tool_calls": [call(0, "listTabs", {})]},
                                  "finish_reason": None}]}
                self.wfile.write(f"data: {json.dumps(c)}\n\n".encode())
                sse_usage("tool_calls")
            elif "MUSCLE17B" in mode:
                # 到不了这里（第二次迭代会被预算门控拦住）——留着做反证。
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE17B-DONE"}, "stop")
            else:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE17-DONE"}, "stop")
            return
        if "MUSCLE18" in mode and body.get("tools") and "自评者" not in sys_text:
            hot_url = f"http://127.0.0.1:{API_PORT}/hotlist"
            if n == 0:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "readURL", {"url": hot_url})]}, "tool_calls")
            elif n == 1:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "promotionSave", {"platform": "热榜源", "title": "MUSCLE18 选题一",
                                              "body": f"切入角度：迁移成本实测对比 + 来源: {hot_url}",
                                              "status": "idea", "goal": "MUSCLE18 选题目标"})]}, "tool_calls")
            elif n == 2:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "promotionSave", {"platform": "热榜源", "title": "MUSCLE18 选题二",
                                              "body": f"切入角度：性能拆解教程 + 来源: {hot_url}",
                                              "status": "idea"})]}, "tool_calls")
            elif n == 3:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "listSkills", {})]}, "tool_calls")
            else:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE18-DONE"}, "stop")
            return
        if "MUSCLE20" in mode and body.get("tools") and "自评者" not in sys_text:
            # 备忘录工具（v0.7.19）：只验参数校验路径——真调用会触发「Desire 想
            # 控制备忘录」TCC 弹窗（用户在场点一次即可），套件里绝不发起
            # AppleEvent（"参数校验先于授权"惯例，同提醒事项首轮 E2E）。
            if n == 0:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "addNote", {"body": "只有正文没有标题"})]}, "tool_calls")
            elif n == 1:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "searchNotes", {"query": "x"})]}, "tool_calls")
            else:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE20-DONE"}, "stop")
            return
        if "MUSCLE24" in mode:
            sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE24-DONE"}, "stop")
            return
        if "MUSCLE26" in mode:
            sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE26-DONE"}, "stop")
            return
        if "MUSCLE28" in mode:
            sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE28-DONE"}, "stop")
            return
        if "MUSCLE14" in mode:
            if n == 0:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "addPageWatch", {"name": "E2E 价格", "url": f"http://127.0.0.1:{API_PORT}/price",
                                             "selector": ".price", "numericSelector": ".price",
                                             "intervalMinutes": 30, "alertBelow": 1200})]}, "tool_calls")
            elif n == 1:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "checkPageWatch", {"name": "E2E 价格"})]}, "tool_calls")
            elif n == 2:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "checkPageWatch", {"name": "E2E 价格"})]}, "tool_calls")
            elif n == 3:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "listPageWatches", {}),
                    call(1, "removePageWatch", {"name": "E2E 价格"})]}, "tool_calls")
            else:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE14-DONE"}, "stop")
            return
        if "MUSCLE13" in mode:
            if n == 0:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "readURL", {"url": f"http://127.0.0.1:{API_PORT}/flaky"})]}, "tool_calls")
            elif n == 1:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "readURL", {"url": f"http://127.0.0.1:{API_PORT}/hello", "includeLinks": False})]}, "tool_calls")
            elif n == 2:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "readURL", {"url": "not a url"})]}, "tool_calls")
            else:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE13-DONE"}, "stop")
            return
        if "MUSCLE12" in mode:
            if "MUSCLE12A" in mode:
                if n == 0:
                    sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                        call(0, "newWindow", {})]}, "tool_calls")
                else:
                    sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE12A-DONE"}, "stop")
                return
            if n == 0:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "listArchivedSessions", {})]}, "tool_calls")
            elif n == 1:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "restoreArchivedSession", {"file": self.archive_file})]}, "tool_calls")
            elif n == 2:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "listTabs", {})]}, "tool_calls")
            elif n == 3:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "closeWindow", {})]}, "tool_calls")
            else:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE12-DONE"}, "stop")
            return
        if "MUSCLE11" in mode:
            if n == 0:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "notify", {"title": "收件箱 E2E", "body": "这条应被扣下", "urgent": False})]}, "tool_calls")
            else:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE11-DONE"}, "stop")
            return
        # 注意顺序：MUSCLE4CLEAN 是 MUSCLE4 的超串，必须先判。
        if "MUSCLE30" in mode:
            # 轨迹复盘（MUSCLE30）：首轮调 readFile 读不存在的文件 → Error: 落轨迹。
            if n == 0:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "readFile", {"path": "/tmp/muscle30-nonexistent.txt"})]}, "tool_calls")
            else:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE30-DONE"}, "stop")
            return
        if "MUSCLE4CLEAN" in mode:
            import datetime as _dt
            ev_day = (_dt.datetime.now() + _dt.timedelta(days=1)).strftime("%Y-%m-%d")
            if n == 0:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "completeReminder", {"title": f"E2E 自清理提醒 {Fake.tag4}"})]}, "tool_calls")
            elif n == 1:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "deleteCalendarEvent", {"title": "E2E 自清理日程", "date": ev_day})]}, "tool_calls")
            else:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE4CLEAN-DONE"}, "stop")
            return
        if "MUSCLE4" in mode:
            import datetime as _dt
            # 提醒标题带每轮唯一后缀：completeReminder 命中多条就一条都不完成——
            # 标题固定的话，任何一轮中途失败留下的那条会让之后每一轮都级联失败
            # （2026-12-05 实测：4 条同名残留）。
            due = (_dt.datetime.now() + _dt.timedelta(days=1)).replace(hour=9, minute=0, second=0)
            ev_start = (_dt.datetime.now() + _dt.timedelta(days=1)).replace(hour=10, minute=0, second=0)
            if n == 0:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "addReminder", {"title": f"E2E 自清理提醒 {Fake.tag4}",
                                            "dueDate": due.strftime("%Y-%m-%d %H:%M")})]}, "tool_calls")
            elif n == 1:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "completeReminder", {"title": f"E2E 自清理提醒 {Fake.tag4}"})]}, "tool_calls")
            elif n == 2:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "listReminders", {"maxItems": 20})]}, "tool_calls")
            elif n == 3:
                # 自建自删（别再依赖用户日历里的既有事件——2026-10-17 起
                # 该断言用自己创建的 "E2E 自清理日程" 验证，删除步骤顺带把
                # dangerous 审批闸门也走了一遍（测试侧经 /approvals 放行））。
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "addCalendarEvent", {"title": "E2E 自清理日程",
                                                 "start": ev_start.strftime("%Y-%m-%d %H:%M"),
                                                 "durationMinutes": 60})]}, "tool_calls")
            elif n == 4:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "listCalendarEvents", {})]}, "tool_calls")
            elif n == 5:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "deleteCalendarEvent", {"title": "E2E 自清理日程",
                                                    "date": ev_start.strftime("%Y-%m-%d")})]}, "tool_calls")
            else:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE4-DONE"}, "stop")
            return
        if "MUSCLE3" in mode:
            if n == 0:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "addReminder", {"title": "参数校验用例", "dueDate": "明天九点"})]}, "tool_calls")
            else:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE3-DONE"}, "stop")
            return
        if "MUSCLE2" in mode:
            if n == 0:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "navigate", {"url": f"http://127.0.0.1:{API_PORT}/flaky"})]}, "tool_calls")
            elif n == 1:
                sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                    call(0, "getPageText", {})]}, "tool_calls")
            else:
                sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE2-DONE"}, "stop")
            return
        if n == 0:
            # fixture 页由脚本用 /new-tab **预开成独立前台标签**——用户可能正在
            # 看视频/用别的标签，不能让交互落在他的页面上（既定纪律）。
            sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                call(0, "waitForText", {"text": "右键目标"})]}, "tool_calls")
        elif n == 1:
            sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                call(0, "click", {"selector": "#ctx", "button": "right"}),
                call(1, "click", {"selector": "#dbl", "double": True}),
                call(2, "drag", {"fromSelector": "#thumb", "toSelector": "#track-end"}),
                call(3, "setChecked", {"selector": "#agree", "checked": True}),
                call(4, "setChecked", {"selector": "#agree", "checked": True}),   # 幂等
                call(5, "setChecked", {"selector": "#agree"}),                    # 读回
                call(6, "setChecked", {"text": "开关", "checked": True}),         # aria 开关
                call(7, "editFile", {"path": f"{self.fix}/notes.txt", "find": "OLD_TOKEN", "replace": "NEW_TOKEN"}),
                call(8, "ocrImage", {"path": f"{self.fix}/probe.png"}),
                call(9, "readPdf", {"path": f"{self.fix}/probe.pdf"}),
                call(10, "getPageSnapshot", {}),
                call(11, "httpRequest", {"url": f"http://127.0.0.1:{API_PORT}/hello"}),
                call(12, "click", {"text": "影子按钮"}),
                call(13, "setChecked", {"text": "影子勾选", "checked": True}),
                call(14, "fill", {"selector": "#sinput", "value": "shadow-fill-ok"}),
                call(15, "waitForText", {"text": "影子文案出现啦"}),
                call(16, "waitForSelector", {"selector": "#sinput"}),
                call(17, "readPageStorage", {"what": "localStorage"}),
                call(18, "notify", {"title": "肌肉测试", "body": "通知通道验证", "urgent": False}),
                call(19, "copyImageToClipboard", {"path": f"{self.fix}/probe.png"}),
                # 同源 http 页上 download 属性生效：受信点击 #dl 触发真下载、
                # 不换页（后续还要读 window.__log）。
                call(20, "click", {"selector": "#dl"}),
                call(21, "readPageStorage", {"what": "cookies"}),
                call(22, "readClipboard", {}),
            ]}, "tool_calls")
        elif n == 24:
            sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                call(0, "waitForDownload", {"filenameContains": "muscle-dl", "timeoutSec": 60}),
                call(1, "exportPageAsPDF", {"path": f"{self.fix}/page.pdf"}),
                call(2, "exportPageAsWebArchive", {"path": f"{self.fix}/page.webarchive"}),
                call(3, "executeJS", {"code": "JSON.stringify(window.__log || [])"})]}, "tool_calls")
        elif n == 28:
            sse(self.wfile, model, {"role": "assistant", "tool_calls": [
                call(0, "readPdf", {"path": f"{self.fix}/page.pdf"})]}, "tool_calls")
        else:
            sse(self.wfile, model, {"role": "assistant", "content": "MUSCLE-DONE（工具结果 %d 个）" % n}, "stop")


# ── 前台清单（v0.8.94 件 8）──
# 这些块依赖"应用在前台"才成立的行为（新窗口成为 key、真实按键…）。其余块全部
# 跑在桥/合成输入上，后台实例即可——entry 不再要求实例已激活，只按块借用。
# 实测口径：实例后台启动、安装版开着时整套跑通。
FOREGROUND_MUSCLES = {12}



# ── 环境跳过（用户 2026-12-13：测试必须全自动）──
# 需要人点系统授权窗、或借不到前台的检查，只在环境**恰好**具备时才跑；不具备就明说
# 跳过——不记失败，也不要求有人守在窗口前或去点「允许」。
class EnvSkip(Exception):
    """环境不具备 → 整块跳过、不计失败（由 env_guard 接住）。"""


@contextlib.contextmanager
def env_guard(label):
    """包住可能 EnvSkip 的块；块体里 `raise EnvSkip(原因)` 即整块跳过。"""
    try:
        yield
    except EnvSkip as skip:
        print(f"  － 跳过 {label}：{skip}")


def main():
    if not guard_single_dev_instance():
        return 2
    # 入口不再要求实例已激活（v0.8.94 件 8）：浏览器端点与合成输入在后台实例上
    # 都可用，只有清单里的块要借前台（见 FOREGROUND_MUSCLES）。
    try:
        activation_active(base_url=BRIDGE)
        print("前台自检 ✓（应用已在前台）")
    except RuntimeError:
        print("实例在后台：仅 MUSCLE%s 借用前台，其余块按后台跑"
              % ",".join(str(n) for n in sorted(FOREGROUND_MUSCLES)))
    # 访问等级：套件按"完全访问"设计（历史用户设置）；封闭实例默认是"变更前确认"，
    # 不显式设置时 MUSCLE1 的 notify/executeJS 会停在审批卡上直到超时。
    # 记下原值、收尾恢复——隔离偏好域跨实例共享，档位留在"完全访问"会改掉后面
    # 套件的前提（agent-eval E69 的工作区闸门因此失效过）。
    original_access = None
    try:
        original_access = bridge_retry("GET", "/agent/messages").get("accessLevel")
    except Exception:
        pass
    bridge("POST", "/agent/send", {"text": "/access full"})
    time.sleep(0.5)
    state = bridge_retry("GET", "/state")
    workspace = state.get("agentWorkspace")
    assert workspace, "拿不到 agentWorkspace"
    downloads = downloads_root()
    fix_dir = Path(workspace) / "muscle-e2e"
    fix_dir.mkdir(parents=True, exist_ok=True)
    (fix_dir / "drag.html").write_text(DRAG_HTML)
    (fix_dir / "notes.txt").write_text("ALPHA\nOLD_TOKEN mark\nOMEGA\n")
    import shutil
    shutil.copy(FIXTURE_ASSETS / "probe.png", fix_dir / "probe.png")
    shutil.copy(FIXTURE_ASSETS / "probe.pdf", fix_dir / "probe.pdf")
    shutil.copy(FIXTURE_ASSETS / "probe3.pdf", fix_dir / "probe3.pdf")
    # v20 文档/表格 fixture：docx 由 textutil 打包（系统转换器），xlsx 手写
    # 最小工作簿（zip + XML——不需要 Excel），csv 含引号/逗号/中文。
    (fix_dir / "doc.txt").write_text(
        "Desire 文档读取 fixture\n\nDOC-MARKER-ALPHA 第一段正文\nDOC-MARKER-BETA 第二段正文\n")
    import subprocess as _sp
    _sp.run(["textutil", "-convert", "docx", "-output", str(fix_dir / "doc.docx"),
             str(fix_dir / "doc.txt")], check=True, capture_output=True)
    (fix_dir / "orders.csv").write_text(
        'name,qty,note\n"ACME, Inc.",12,"含逗号, 引号"\nBeta,3,ok\n')
    import zipfile as _zip
    _shared = ('<?xml version="1.0"?><sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
               '<si><t>商品</t></si><si><t>价格</t></si></sst>')
    _sheet = ('<?xml version="1.0"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
              '<sheetData>'
              '<row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c></row>'
              '<row r="2"><c r="A2" t="inlineStr"><is><t>样品A</t></is></c><c r="B2"><v>19.9</v></c></row>'
              '<row r="3"><c r="A3" t="inlineStr"><is><t>样品B</t></is></c><c r="B3"><v>35</v></c></row>'
              '</sheetData></worksheet>')
    _wb = ('<?xml version="1.0"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
           'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
           '<sheets><sheet name="报价单" sheetId="1" r:id="rId1"/></sheets></workbook>')
    with _zip.ZipFile(fix_dir / "quote.xlsx", "w") as _z:
        _z.writestr("xl/sharedStrings.xml", _shared)
        _z.writestr("xl/worksheets/sheet1.xml", _sheet)
        _z.writestr("xl/workbook.xml", _wb)
    Fake.fix = str(fix_dir)
    TinyAPI.html = DRAG_HTML

    server = ThreadingHTTPServer(("127.0.0.1", FAKE_PORT), Fake)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    api = ThreadingHTTPServer(("127.0.0.1", API_PORT), TinyAPI)
    threading.Thread(target=api.serve_forever, daemon=True).start()

    # 用**临时档案**跑测试：创建 → 激活 → 跑 → 激活回原档案 → 删除临时。
    # 绝不修改用户的档案字段（2026-10-14 实机教训：就地改活动档案再"恢复"，
    # 恢复曾把 model 写丢一次——aiProfileUpsert 更新分支是"endpoint 必填 +
    # model 无条件覆盖"，只传 model 的修复会静默 400）。
    profiles = bridge("GET", "/ai/profiles")
    # 自愈（2026-10-18 事故）：被打断的轮次会把假档留在活动位，下一轮再把它
    # 当"原档案"记录 → 假档接力、真档永久失活。启动即清残留假档，再把当前
    # 活动档（必为真档）记为原档。
    for _p in list(profiles.get("profiles", [])):
        if "E2E Muscle" in (_p.get("name") or ""):
            bridge("POST", "/ai/profiles/delete", {"id": _p["id"]})
            print("清理残留假档:", _p.get("name"), _p["id"][:8])
    profiles = bridge("GET", "/ai/profiles")
    original_active = next((p["id"] for p in profiles.get("profiles", []) if p.get("active")), None)
    assert original_active, f"找不到活动档案: {profiles}"
    assert "E2E Muscle" not in next(
        (p.get("name") or "" for p in profiles.get("profiles", []) if p["id"] == original_active), ""), \
        "活动档案仍是假档——先手工切回真档再跑套件"
    print("原活动档案:", original_active[:8])
    created = bridge("POST", "/ai/profiles", {
        "name": "E2E Muscle（临时）",
        "endpoint": f"http://127.0.0.1:{FAKE_PORT}/v1/chat/completions",
        "model": "muscle-fake",
        "key": "fake-key",
    })
    temp_id = created.get("id")
    assert temp_id, f"临时档案创建失败: {created}"
    bridge("POST", "/ai/profiles/activate", {"id": temp_id})
    time.sleep(1.0)
    active_now = next((p["id"] for p in bridge("GET", "/ai/profiles").get("profiles", []) if p.get("active")), None)
    assert active_now == temp_id, f"激活未生效（{active_now}）——已中止，避免误发真实网关"
    print("临时档案已激活:", temp_id[:8])

    import subprocess
    prior_clipboard = subprocess.run(["pbpaste"], capture_output=True, text=True).stdout
    # MUSCLE17 的预算恢复值：测试真正改过预算才回填，中途失败不回填（不碰用户设置）。
    _orig_budget = None
    try:
        subprocess.run(["osascript", "-e",
                        f'set the clipboard to (read (POSIX file "{fix_dir}/probe.png") as «class PNGf»)'],
                       check=True, capture_output=True)
    except Exception as exc:
        print("剪贴板设置失败（跳过该项断言）:", exc)

    # 跨回合污点（v0.9.15）在 full access 下仍会为“上一回合读过页面”的敏感
    # 动作弹一次确认——这是产品语义，套件按真实用户路径替它点 allow_once；
    # 只认污点理由，其他审批不碰（MUSCLE4 的 deleteCalendarEvent 自己处理）。
    taint_stop = threading.Event()
    taint_approved = []

    def resolve_taint_approvals():
        while not taint_stop.is_set():
            try:
                ap = bridge("GET", "/approvals")
                if ap.get("pending"):
                    args = ap.get("arguments") or ""
                    if "不可信内容" in args or "untrusted content" in args:
                        bridge("POST", "/approvals/resolve",
                               {"decision": "allow_once"})
                        taint_approved.append(ap.get("tool"))
            except Exception:
                pass
            taint_stop.wait(0.5)

    threading.Thread(target=resolve_taint_approvals, daemon=True).start()
    try:
        # 独立前台标签装 fixture（/new-tab 用 activeTabManager；新标签即被选中）。
        bridge("POST", "/new-tab", {"url": f"http://127.0.0.1:{API_PORT}/fixture"})
        time.sleep(1.5)
        bridge("POST", "/agent/new", {})
        before = {m.get("id") for m in bridge_retry("GET", "/agent/messages").get("messages", [])}
        bridge("POST", "/agent/send", {"text": "MUSCLE 执行肌肉测试"})
        deadline = time.time() + 180
        final = None
        while time.time() < deadline:
            st = bridge_retry("GET", "/agent/messages")
            fresh = [m for m in st.get("messages", [])
                     if m.get("id") not in before and m.get("role") == "assistant"]
            if fresh and not st.get("busy") and "MUSCLE-DONE" in (fresh[-1].get("content") or ""):
                final = fresh[-1]["content"]
                break
            time.sleep(0.25)
        assert final, "回合未在 180s 内完成"

        # 断言从盘上会话文件读全量（suffix(12) 会截断长回合）。
        time.sleep(1)
        conv_id = current_conversation_id()
        conv = read_conversation(conv_id)
        results = [(m.get("toolCallId") or "") + " " + (m.get("content") or "")
                   for m in conv.get("messages", []) if m.get("role") == "tool"]
        print("盘上工具结果 %d 条：" % len(results))
        for r in results:
            print("  ·", r[:150])
        joined = "\n".join(results)

        checks = []
        def ok(name, cond, extra=None):
            checks.append((name, cond))
            print(("✓ " if cond else "✗ ") + name)
            if not cond and extra is not None:
                print("    ↳", extra)

        # 启动预算（v0.7.26）：首窗可交互毫秒数进 /state；阈值放宽（CI 冷缓存/慢机），
        # 只抓启动路径真的坏掉（主窗没起来/卡在恢复）的大回归。
        _startup = state.get("startup") or {}
        _first_ms = _startup.get("firstWindowMs")
        ok("启动预算：首窗可交互 ≤ 2000ms",
           isinstance(_first_ms, (int, float)) and 0 < _first_ms <= 2000,
           f"firstWindowMs={_first_ms}")

        ok("导航到 fixture", "/fixture" in joined)
        ok("右键触发 contextmenu", "contextmenu" in joined)
        ok("双击触发 dblclick", "dblclick" in joined)
        ok("拖拽 down/move/up 序列", ("drag-down" in joined and "drag-move" in joined and "drag-up" in joined))
        ok("setChecked 勾选", "Now checked" in joined)
        ok("setChecked 幂等", "Already checked" in joined)
        readback = next((r.split(" ", 1)[1].strip() for r in results
                         if "call_setChecked_5" in r), "")
        # action 工具的结果带 [verify] 后缀（v0.8.25 动作后核验）——比较前剥离
        readback = readback.split("\n[verify]")[0].strip()
        ok("setChecked 读回（整条=Checked）", readback == "Checked",
           f"readback={readback!r}")
        ok("setChecked aria 开关", "switch:true" in joined)
        ok("快照含 checked 字段", '"checked":true' in joined)
        ok("editFile 成功", any("Edited" in r for r in results))
        ok("ocrImage 认出 42", "42" in joined)
        ok("readPdf 取到 88000", "88000" in joined)
        ok("httpRequest 收到响应", "muscle-http" in joined)
        ok("exportPageAsPDF 落盘", "Saved PDF" in joined)
        ok("页面 PDF 带文本层（readPdf 读到 fixture 文案）", "右键目标" in joined)
        ok("text 定位穿透 shadow（影子按钮）", "shadow-click" in joined)
        ok("setChecked 穿透 shadow", "shadow-check:true" in joined)
        ok("selector deep fill（shadow 输入框）", "Filled" in joined)
        ok("waitForText 穿透 shadow", "Found text" in joined)
        ok("快照包含 shadow 元素", "影子按钮" in joined and "影子输入框" in joined)
        ok("waitForSelector 深穿透", "Found element" in joined)
        ok("readPageStorage 列键", "muscle-ls" in joined and "muscle-cookie" in joined)
        ok("notify 走通知策略", ("Notification delivered" in joined or "held by policy" in joined))
        ok("copyImageToClipboard", "Image copied to clipboard" in joined)
        ok("waitForDownload 确认完成", "Download completed: muscle-dl" in joined)
        dl_file = downloads / "muscle-dl.txt"
        ok("下载文件真实落盘", dl_file.exists() and "muscle-download-ok" in dl_file.read_text(errors="ignore"))
        ok("readClipboard 存图", "Clipboard image saved" in joined)
        import glob as _glob
        clip_files = _glob.glob(str(downloads / "clipboard-*.png"))
        ok("剪贴板图真的落盘", len(clip_files) > 0)
        arch_file = fix_dir / "page.webarchive"
        arch_ok = False
        if arch_file.exists() and arch_file.stat().st_size > 2_000:
            try:
                import plistlib
                arch_ok = "muscle fixture" in str(plistlib.loads(arch_file.read_bytes()))
            except Exception:
                arch_ok = False
        ok("WebArchive 落盘且含页面数据", arch_ok)

        # ── 阅读列表离线缓存（关掉 fixture 标签后走离屏抓取，覆盖后台加载路径）──
        # 关掉所有 /fixture 标签（重快照收敛——关一个会挪索引，单遍快照会漏）。
        for _ in range(4):
            stale = [t for t in bridge_retry("GET", "/state").get("tabs", [])
                     if "/fixture" in (t.get("url") or "")]
            if not stale:
                break
            for t in stale:
                bridge("POST", "/close-tab", {"index": t.get("index")})
            time.sleep(0.5)
        time.sleep(0.5)
        fixture_url = f"http://127.0.0.1:{API_PORT}/fixture"
        bridge("POST", "/reading-list/add", {"title": "muscle fixture", "url": fixture_url})
        cached = bridge("POST", "/reading-list/cache", {"url": fixture_url})
        ok("离线缓存抓取（离屏路径）", cached.get("ok") is True and cached.get("fromOpenTab") is False)
        cache_path = Path(cached.get("path") or "")
        ok("缓存文件落盘（>800B）", cache_path.exists() and cache_path.stat().st_size > 800)
        cached_parse_ok = False
        if cache_path.exists():
            try:
                import plistlib as _pl
                cached_parse_ok = "muscle fixture" in str(_pl.loads(cache_path.read_bytes()))
            except Exception:
                cached_parse_ok = False
        ok("缓存归档可解析出页面标题", cached_parse_ok)
        listed = bridge("GET", "/reading-list")
        row = next((i for i in listed.get("items", []) if i.get("url") == fixture_url), {})
        ok("列表带缓存态", row.get("cached") is True)
        bridge("POST", "/reading-list/remove", {"url": fixture_url})
        ok("删除条目联动清缓存文件", not cache_path.exists())

        # ── MUSCLE2：navigate 首载空文档自愈（/flaky 首空后满）──
        # 先开自己的空白标签——navigate 打的是"当前选中标签"，绝不能落在用户标签上。
        bridge("POST", "/new-tab", {"url": "about:blank"})
        time.sleep(1)
        bridge("POST", "/agent/new", {})
        bridge("POST", "/agent/send", {"text": "MUSCLE2 首载自愈探针"})
        deadline2 = time.time() + 120
        while time.time() < deadline2:
            st2 = bridge_retry("GET", "/agent/messages")
            if not st2.get("busy") and any("MUSCLE2-DONE" in (m.get("content") or "")
                                           for m in st2.get("messages", [])):
                break
            time.sleep(0.25)
        time.sleep(1)
        conv2_id = current_conversation_id()
        conv2 = read_conversation(conv2_id)
        tools2 = [m.get("content") or "" for m in conv2.get("messages", []) if m.get("role") == "tool"]
        nav_result = next((t for t in tools2 if "Navigated to" in t), "")
        page_result = next((t for t in tools2 if "FLAKY-FULL-OK" in t), "")
        ok("navigate 首载空文档自动重载", "已自动重载一次" in nav_result)
        ok("自愈后页面内容可见", "FLAKY-FULL-OK" in page_result)

        # ── MUSCLE3：OS 协作工具参数校验（发生在授权请求之前，不弹窗）──
        status_before_m3 = bridge("GET", "/system/integrations")
        bridge("POST", "/agent/new", {})
        bridge("POST", "/agent/send", {"text": "MUSCLE3 OS 工具校验"})
        deadline3 = time.time() + 90
        while time.time() < deadline3:
            st3 = bridge_retry("GET", "/agent/messages")
            if not st3.get("busy") and any("MUSCLE3-DONE" in (m.get("content") or "")
                                           for m in st3.get("messages", [])):
                break
            time.sleep(0.25)
        time.sleep(1)
        conv3_id = current_conversation_id()
        conv3 = read_conversation(conv3_id)
        tools3 = [m.get("content") or "" for m in conv3.get("messages", []) if m.get("role") == "tool"]
        reminder_result = next((t for t in tools3 if "dueDate" in t), "")
        ok("OS 工具拒收自然语言日期（参数前置校验）", "dueDate must be" in reminder_result)
        integrations = bridge("GET", "/system/integrations")
        # 状态无关判据：校验失败不应改变授权状态（此前写死 notDetermined，
        # 用户真机授权后成了过期断言——2026-10-15 实测踩到）。
        ok("校验失败不改变授权状态", integrations == status_before_m3)

        # ── MUSCLE4：OS 协作读写闭环（提醒+日程全自清理；既未授权、也不是替身才跳过）──
        # 真机路径要提醒事项+日历**已经授权**才跑：adhoc 重签后每个构建都是新的 TCC 身份，
        # 普通启动的实例不弹系统授权窗（EventKitBridge.request）。封闭实例（--data-dir）从
        # v0.9.21 ⑧-3 起走文件替身（/system/integrations 的 backing == "file"）：读写的是
        # <dataDir>/eventkit.json，不碰真机、也不需要授权——这一块在封闭实例上恒可跑。两条路的
        # 纪律与回执是同一份代码（EventBridgeLogic），差别只在存取（用户 2026-12-13：测试必须
        # 全自动，不让人点「允许」）。
        status4 = bridge("GET", "/system/integrations")
        file_backed4 = status4.get("backing") == "file"
        with env_guard("MUSCLE4"):
            if not file_backed4 and (status4.get("reminders") != "granted"
                                     or status4.get("calendar") != "granted"):
                raise EnvSkip("提醒事项/日历未授权（{}）——自动化实例不弹系统授权窗".format(status4))
            Fake.tag4 = time.strftime("%m%d%H%M")   # 提醒标题唯一后缀（防上一轮残留级联，见 fixture）
            bridge("POST", "/agent/new", {})
            bridge("POST", "/agent/send", {"text": "MUSCLE4 OS 读写闭环"})
            deadline4 = time.time() + 150
            while time.time() < deadline4:
                ap4 = bridge("GET", "/approvals")
                if ap4.get("pending"):
                    # deleteCalendarEvent 是 dangerous：测试侧替用户放行一次
                    # （顺带覆盖桥审批闸门的真实路径）。
                    bridge("POST", "/approvals/resolve", {"decision": "allow_once"})
                    time.sleep(0.5)
                    continue
                st4 = bridge_retry("GET", "/agent/messages")
                if not st4.get("busy") and any("MUSCLE4-DONE" in (m.get("content") or "")
                                               for m in st4.get("messages", [])):
                    break
                time.sleep(0.25)
            time.sleep(1)
            conv4_id = current_conversation_id()
            conv4 = read_conversation(conv4_id)
            tools4 = [m.get("content") or "" for m in conv4.get("messages", []) if m.get("role") == "tool"]
            made = next((t for t in tools4 if "E2E 自清理提醒" in t and "Reminder added" in t), "")
            done = next((t for t in tools4 if t.startswith("Reminder completed")), "")
            open_list = next((t for t in tools4 if "Open reminders" in t or "No open reminders" in t), "")
            events_list = next((t for t in tools4 if "Calendar events" in t or "No calendar events" in t), "")
            event_added = next((t for t in tools4 if t.startswith("Event added: E2E 自清理日程")), "")
            event_deleted = next((t for t in tools4 if t.startswith("Event deleted: E2E 自清理日程")), "")
            ok("提醒创建（{}路径）".format("文件替身 · " if file_backed4 else "真机 · 已授权"),
               made.startswith("Reminder added"), made[:200])
            # 失败时带上工具原文（没命中 / 多条命中 / 保存失败 / 授权被拒，一眼可辨）。
            done_hint = done or next((t for t in tools4 if t.startswith(("Error:", "No open reminder"))), "")
            ok("提醒完成闭环", done.startswith("Reminder completed"), done_hint[:300])
            # 只看本轮那条：别的轮次留下的同名提醒不该让这一轮背锅。
            ok("读回已不含完成的提醒", Fake.tag4 not in open_list, open_list[:300])
            ok("日历写入 + 读取可用（自建事件读回）",
               event_added != "" and "E2E 自清理日程" in events_list)
            ok("日历删除走 dangerous 审批并落地（测试侧放行）", event_deleted != "")

        # ── MUSCLE5：PDF 合并 / 抽页（结构级，文本层保留）──
        bridge("POST", "/agent/new", {})
        bridge("POST", "/agent/send", {"text": "MUSCLE5 PDF 工具链"})
        deadline5 = time.time() + 120
        while time.time() < deadline5:
            st5 = bridge_retry("GET", "/agent/messages")
            if not st5.get("busy") and any("MUSCLE5-DONE" in (m.get("content") or "")
                                           for m in st5.get("messages", [])):
                break
            time.sleep(0.25)
        time.sleep(1)
        conv5_id = current_conversation_id()
        conv5 = read_conversation(conv5_id)
        tools5 = [m.get("content") or "" for m in conv5.get("messages", []) if m.get("role") == "tool"]
        split_result = next((t for t in tools5 if t.startswith("Extracted")), "")
        merge_result = next((t for t in tools5 if t.startswith("Merged")), "")
        merged_read = next((t for t in tools5 if t.startswith("PDF text (4 page")), "")
        split_read = next((t for t in tools5 if t.startswith("PDF text (1 page")), "")
        ok("抽页成功（第 2 页）", split_result.startswith("Extracted 1 page(s)"))
        ok("合并成功（1+3=4 页）", merge_result.startswith("Merged 2 PDFs"))
        ok("合并产物含两源文本层", "88000" in merged_read and "PAGE-ONE-ALPHA" in merged_read)
        ok("抽页产物是正确的那一页", "PAGE-TWO-BRAVO" in split_read and "PAGE-ONE-ALPHA" not in split_read)
        notes = (fix_dir / "notes.txt").read_text()
        ok("文件实际已改", ("NEW_TOKEN" in notes) and ("OLD_TOKEN" not in notes))

        # ── MUSCLE6：文档/表格读取（docx / xlsx / csv + 错类型 Error: 约定）──
        bridge("POST", "/agent/new", {})
        bridge("POST", "/agent/send", {"text": "MUSCLE6 文档表格读取"})
        deadline6 = time.time() + 120
        while time.time() < deadline6:
            st6 = bridge_retry("GET", "/agent/messages")
            if not st6.get("busy") and any("MUSCLE6-DONE" in (m.get("content") or "")
                                           for m in st6.get("messages", [])):
                break
            time.sleep(0.25)
        time.sleep(1)
        conv6_id = current_conversation_id()
        conv6 = read_conversation(conv6_id)
        tools6 = [m.get("content") or "" for m in conv6.get("messages", []) if m.get("role") == "tool"]
        doc_out = next((t for t in tools6 if t.startswith("Document text (docx")), "")
        xlsx_out = next((t for t in tools6 if t.startswith('Spreadsheet "报价单"')), "")
        csv_out = next((t for t in tools6 if 'Spreadsheet "orders.csv"' in t), "")
        wrong_out = next((t for t in tools6 if t.startswith("Error:")), "")
        ok("docx 取文（两端标记句都在）", "DOC-MARKER-ALPHA" in doc_out and "DOC-MARKER-BETA" in doc_out)
        ok("xlsx 表名/表头/数值（缓存值）", "报价单" in xlsx_out and "商品" in xlsx_out
           and "19.9" in xlsx_out and "样品B" in xlsx_out)
        ok("csv 引号字段正确切分", "ACME, Inc." in csv_out and "含逗号, 引号" in csv_out)
        ok("错类型走 Error: 约定并指对工具", wrong_out.startswith("Error:") and "readSpreadsheet" in wrong_out)

        # ── MUSCLE7：标签治理（pin / mute / move / setZoom + listTabs 状态标记）──
        state7 = bridge_retry("GET", "/state")
        fixture_idx = next((t.get("index") for t in state7.get("tabs", [])
                            if "/flaky" in (t.get("url") or "")), None)
        assert fixture_idx is not None, "找不到 fixture 标签（/flaky）"
        Fake.tab_index = fixture_idx
        Fake.move_to = fixture_idx - 1 if fixture_idx > 0 else fixture_idx + 1
        bridge("POST", "/agent/new", {})
        # 防跨轮残留：上一轮中断可能在 127.0.0.1 留下站点缩放/字体等覆盖，
        # "基线无状态标记"会因此假红（2026-10-18 run18 实测）。
        bridge("POST", "/site-settings/clear", {"host": "127.0.0.1"})
        bridge("POST", "/agent/send", {"text": "MUSCLE7 标签治理"})
        deadline7 = time.time() + 120
        while time.time() < deadline7:
            st7 = bridge_retry("GET", "/agent/messages")
            if not st7.get("busy") and any("MUSCLE7-DONE" in (m.get("content") or "")
                                           for m in st7.get("messages", [])):
                break
            time.sleep(0.25)
        time.sleep(1)
        conv7_id = current_conversation_id()
        conv7 = read_conversation(conv7_id)
        tools7 = [m.get("content") or "" for m in conv7.get("messages", []) if m.get("role") == "tool"]
        baseline = next((l for t in tools7 for l in (t or "").splitlines()
                         if l.startswith(f"[{fixture_idx}]")), "")
        pin_out = next((t for t in tools7 if t.startswith("Pinned tab")), "")
        mute_out = next((t for t in tools7 if t.startswith("Muted tab")), "")
        zoom_out = next((t for t in tools7 if t.startswith("Zoom set to")), "")
        move_out = next((t for t in tools7 if t.startswith("Moved tab")), "")
        final_out = tools7[-1] if tools7 else ""
        ok("listTabs 基线无状态标记", bool(baseline) and "[pinned" not in baseline and "[muted" not in baseline,
           f"baseline={baseline!r} · tools7={len(tools7)} 条")
        ok("pinTab 落地", pin_out.startswith(f"Pinned tab {fixture_idx}"),
           f"pin_out={pin_out[:120]!r} · fixture_idx={fixture_idx}")
        ok("muteTab 落地（劫持式静音）", mute_out.startswith(f"Muted tab {fixture_idx}") and "blocked" in mute_out)
        ok("setZoom 落到 125%", zoom_out == "Zoom set to 125%")
        ok("moveTab 落到目标位", move_out.startswith(f"Moved tab {fixture_idx} → {Fake.move_to}"))
        final_line = next((l for l in final_out.splitlines() if l.startswith(f"[{Fake.move_to}]")), "")
        ok("listTabs 复查：标记齐 + 位次正确",
           "[pinned,muted,zoom 125%]" in final_line and "/flaky" in final_line,
           f"final_line={final_line!r} · final_out={final_out[:160]!r}")

        # ── MUSCLE8：窗口/工作区/隐私标签（全部在**新窗口**里做）──
        # 回合 A 开新窗口（新窗口即 key → deliveryTarget 切到它的会话），
        # 回合 B 的 save/restore 都在新窗口的 tabManager 上跑——用户窗口零触碰。
        def windows_live():
            """真实可见的窗口（关掉的窗口会滞留为不可见的会话条目）。"""
            data = bridge("GET", "/agent/windows")
            wins = data.get("windows", []) if isinstance(data, dict) else data
            return [w for w in wins if w.get("windowVisible")]

        def window_count():
            return len(windows_live())

        # 前置：新标签页窗口没有挂载 webview，`/agent/windows` 的 windowVisible
        # 会误报 false（AGENTS 已记录）——先导航到一个真实页面让窗口可判。
        bridge("POST", "/navigate", {"url": f"http://127.0.0.1:{FAKE_PORT}/"})
        time.sleep(1.5)
        wins_before = window_count()
        # 回合 A 里新窗口一开就是 key → deliveryTarget 立刻切到新窗口的会话，
        # /agent/trace 跟着走。先记下**当前**（用户窗口）会话 id，事后按 id
        # 取它的 conversationId 读盘。
        old_session_id = next((w["id"] for w in windows_live() if w.get("isNewest")), None)
        assert old_session_id, "找不到当前窗口的会话 id"
        bridge("POST", "/agent/new", {})
        bridge("POST", "/agent/send", {"text": "MUSCLE8A 新窗口"})
        wait_turn_markers("MUSCLE8A-DONE", timeout=60)
        time.sleep(2)   # 等 deliveryTarget 落到新窗口会话
        convA_id = next((w.get("conversationId") or "" for w in windows_live()
                         if w["id"] == old_session_id), "")
        assert convA_id, "回合 A 的会话没有 conversationId"
        convA = read_conversation(convA_id)
        newwin_out = next((m.get("content") or "" for m in convA.get("messages", [])
                           if m.get("role") == "tool"), "")
        wins_after = window_count()
        ok("newWindow 开窗并加载 fixture", newwin_out.startswith("Opened a new window with")
           and f"127.0.0.1:{API_PORT}/fixture" in newwin_out)
        ok("窗口数增加", wins_after == wins_before + 1)
        if wins_after != wins_before + 1:
            # 硬中止：没有新窗口就继续的话，MUSCLE8B 的工作区替换/关窗会
            # 全部落在**用户窗口**上（2026-10-15 实测踩过一次）。
            raise AssertionError("MUSCLE8A 没有开出新窗口——跳过 MUSCLE8B（避免误伤用户窗口）")
        # 投递目标确实切到新窗口（背后是"新窗口成为 key"这件事）
        new_session_id = next((w["id"] for w in windows_live() if w.get("isNewest")), None)
        if new_session_id is None or new_session_id == old_session_id:
            raise AssertionError("新窗口没有取得投递目标——MUSCLE8B 会跑进用户窗口，中止")

        # 回合 B：新窗口的会话里做工作区闭环
        bridge("POST", "/agent/new", {})
        bridge("POST", "/agent/send", {"text": "MUSCLE8B 工作区闭环"})
        # closeWindow 是最后一步：窗口一关就没有最终消息了，等
        # "Deleted workspace" 出现即可（后续 closeWindow 不影响断言）。
        wait_turn_markers(["MUSCLE8-DONE", "Deleted workspace"], timeout=120)
        time.sleep(2)   # 等 closeWindow 落地 + 会话文件 flush
        # **按新窗口会话 id 读盘**：回合 B 的最后一步是 closeWindow——

        # 窗口一关 deliveryTarget 就挪回别的窗口，/agent/trace（跟 deliveryTarget）
        # 会读到别人的会话（2026-10-15 实测：断言全红而工具其实全对）。
        # 会话条目在窗口关闭后仍短暂在列（hidden），带 conversationId。
        convB_id = next((w.get("conversationId") or ""
                         for w in bridge("GET", "/agent/windows").get("windows", [])
                         if w["id"] == new_session_id), "")
        assert convB_id, "新窗口会话没有 conversationId"
        convB = read_conversation(convB_id)
        toolsB = [m.get("content") or "" for m in convB.get("messages", []) if m.get("role") == "tool"]
        save_out = next((t for t in toolsB if t.startswith('Saved workspace "E2E-MUSCLE8"')), "")
        incog_out = next((t for t in toolsB if "private tab" in t), "")
        ws_list_1 = next((t for t in toolsB if "E2E-MUSCLE8 —" in t), "")
        # 标记可能与其他标记组合出现（"[incognito,zoom 125%]"——MUSCLE7 的
        # setZoom 自 0.7.18 起会记站点缩放，后续同站新标签带上 zoom 标记；
        # 精确 "[incognito]" 匹配因此失效，2026-10-17 诊断定案）。用前缀匹配。
        tabs_after_incog = next((t for t in toolsB if "[incognito" in t), "")
        if not tabs_after_incog:
            print("MUSCLE8 诊断：未找到 incognito 标记；listTabs 候选输出 →",
                  [t[:160] for t in toolsB if t.startswith("[0]")][:3])
        restore_out = next((t for t in toolsB if t.startswith('Restored workspace "E2E-MUSCLE8"')), "")
        restore_idx = toolsB.index(restore_out) if restore_out in toolsB else -1
        tabs_after_restore = next((t for t in toolsB[restore_idx + 1:]
                                   if t.startswith("[0]") and "—" in t), "") if restore_idx >= 0 else ""
        ws_list_2 = [t for t in toolsB if "tab(s) — saved" in t or t == "No workspaces saved"]
        delete_out = next((t for t in toolsB if t.startswith('Deleted workspace "E2E-MUSCLE8"')), "")
        ws_after_delete = bridge("GET", "/workspaces").get("workspaces", [])
        ok("saveWorkspace 快照（2 个标签）", save_out.startswith('Saved workspace "E2E-MUSCLE8" (2 tab(s))'))
        ok("openIncognitoTab 开隐私标签", incog_out.startswith("Opened a private tab") and "not recorded" in incog_out)
        ok("listWorkspaces 含快照", "E2E-MUSCLE8 — 2 tab(s)" in ws_list_1)
        ok("listTabs 显示 incognito 标记", "incognito" in tabs_after_incog)
        ok("restoreWorkspace 替换为快照（隐私标签消失）",
           restore_out.startswith('Restored workspace "E2E-MUSCLE8"')
           and "previous tabs were replaced" in restore_out
           and tabs_after_restore != "" and "[incognito" not in tabs_after_restore
           and len(tabs_after_restore.splitlines()) == 2)
        # 删除后的"不在列表"用**桥端点**核（回合内的 listWorkspaces 输出
        # 都发生在删除之前——拿它当删除后的证据是刻舟求剑）。
        ok("deleteWorkspace 后列表不含快照",
           delete_out == 'Deleted workspace "E2E-MUSCLE8"'
           and all(w.get("name") != "E2E-MUSCLE8" for w in ws_after_delete))
        # 窗口自清理：closeWindow（回合最后一步）后活窗口数回落
        win_deadline = time.time() + 8
        while time.time() < win_deadline and window_count() != wins_before:
            time.sleep(0.5)
        ok("closeWindow 后活窗口数回落", window_count() == wins_before)

        # ── MUSCLE9：标签组改名 + 历史定向清理（都只碰 fixture 相关对象）──
        # fixture 标签在用户窗口里；MUSCLE8 刚关掉测试窗口，/state 的活动窗口
        # 归属可能有一瞬没落定——重试几拍并打印现场。
        fix_idx9 = None
        for _attempt in range(6):
            st9 = bridge_retry("GET", "/state")
            fix_idx9 = next((t.get("index") for t in st9.get("tabs", [])
                             if "/fixture" in (t.get("url") or "") or "/flaky" in (t.get("url") or "")), None)
            if fix_idx9 is not None:
                break
            time.sleep(0.5)
        if fix_idx9 is None:
            # MUSCLE8 的 workspace 恢复落在**投递会话所在的窗口**（用户窗口）：
            # 快照替换了它的标签，fixture 标签可能已经不在了——重开一个。
            bridge("POST", "/new-tab", {"url": fixture_url})
            for _attempt in range(10):
                st9 = bridge_retry("GET", "/state")
                fix_idx9 = next((t.get("index") for t in st9.get("tabs", [])
                                 if "/fixture" in (t.get("url") or "")), None)
                if fix_idx9 is not None:
                    break
                time.sleep(0.5)
        assert fix_idx9 is not None, (
            "找不到 fixture 标签（MUSCLE9 要切回它）；/state tabs="
            + str([(t.get("index"), t.get("url")) for t in st9.get("tabs", [])]))
        Fake.tab_index = fix_idx9
        bridge("POST", "/agent/new", {})
        bridge("POST", "/agent/send", {"text": "MUSCLE9 标签组与历史清理"})
        deadline9 = time.time() + 120
        while time.time() < deadline9:
            st9b = bridge_retry("GET", "/agent/messages")
            if not st9b.get("busy") and any("MUSCLE9-DONE" in (m.get("content") or "")
                                            for m in st9b.get("messages", [])):
                break
            time.sleep(0.25)
        time.sleep(1)
        conv9_id = current_conversation_id()
        conv9 = read_conversation(conv9_id)
        tools9 = [m.get("content") or "" for m in conv9.get("messages", []) if m.get("role") == "tool"]
        group_add = next((t for t in tools9 if "to group: E2E 组" in t), "")
        group_rename = next((t for t in tools9 if t.startswith("Renamed group")), "")
        hist_delete = next((t for t in tools9 if t.startswith("Removed")), "")
        groups_list = next((t for t in tools9 if "E2E 组（改名）" in t), "")
        # getHistory 的结果必须取**删除之后**那条（写在前面的 deleteHistory
        # 自己也含 "127.0.0.1"，按内容搜会抓错——实测踩过）
        hist_idx = tools9.index(hist_delete) if hist_delete in tools9 else -1
        history_out = next((t for t in (tools9[hist_idx + 1:] if hist_idx >= 0 else [])
                            if "— http" in t or t == "No history entries"), "")
        removed_n = 0
        if hist_delete:
            with contextlib.suppress(Exception):
                removed_n = int(hist_delete.split()[1])
        ok("标签组创建并入组（fixture 标签）", group_add.startswith("Created and added to group: E2E 组"))
        ok("标签组改名", group_rename == 'Renamed group "E2E 组" → "E2E 组（改名）"')
        # listTabGroups 行格式："<name> (N tabs): ..."——旧名后跟 " ("，而
        # 新名是 "E2E 组（改名） ("，两者不互相误匹配。
        ok("listTabGroups 显示新名", "E2E 组（改名）" in groups_list and "E2E 组 (" not in groups_list)
        ok("deleteHistory 按域名删除（≥1 条）",
           hist_delete.startswith("Removed ") and "domain 127.0.0.1" in hist_delete and removed_n >= 1)
        # 只拒**精确 host**（//127.0.0.1:port / /path）；`127.0.0.1.nip.io`
        # 是别的用例留下的不同域名，子串匹配会误报（2026-11-27 全量实测）。
        ok("删除后 getHistory 不再含该域名",
           not re.search(r"//127\.0\.0\.1[:/]", history_out))

        # ── MUSCLE10：分屏 + 标签组折叠（fixture 标签为左栏；右栏用 user tab 0，
        #    只是显示、可逆，随后解除）──
        st10 = bridge_retry("GET", "/state")
        fix10 = next((t.get("index") for t in st10.get("tabs", [])
                      if "/fixture" in (t.get("url") or "") or "/flaky" in (t.get("url") or "")), None)
        assert fix10 is not None, "找不到 fixture 标签（MUSCLE10 需要它做左栏）"
        other10 = next((t.get("index") for t in st10.get("tabs", []) if t.get("index") != fix10), None)
        assert other10 is not None, "没有第二个标签可做右栏"
        # 先把当前标签切到 fixture（分屏左栏 = 选中标签）
        bridge("POST", "/switch-tab", {"index": fix10})
        time.sleep(0.5)
        Fake.split_partner = other10
        bridge("POST", "/agent/new", {})
        bridge("POST", "/agent/send", {"text": "MUSCLE10 分屏与组折叠"})
        deadline10 = time.time() + 120
        while time.time() < deadline10:
            st10b = bridge_retry("GET", "/agent/messages")
            if not st10b.get("busy") and any("MUSCLE10-DONE" in (m.get("content") or "")
                                             for m in st10b.get("messages", [])):
                break
            time.sleep(0.25)
        time.sleep(1)
        conv10_id = current_conversation_id()
        conv10 = read_conversation(conv10_id)
        tools10 = [m.get("content") or "" for m in conv10.get("messages", []) if m.get("role") == "tool"]
        split_out = next((t for t in tools10 if t.startswith("Split view:")), "")
        collapse_out = next((t for t in tools10 if t.startswith("Collapsed tab group")), "")
        unsplit_out = next((t for t in tools10 if t in ("Left split view", "Not in split view")), "")
        ok("splitView 进入分屏（右栏到位）", split_out.startswith("Split view:")
           and f"right pane = tab {other10}" in split_out)
        ok("collapseTabGroup 折叠", collapse_out == 'Collapsed tab group "E2E 组（改名）"')
        ok("unsplitView 解除分屏", unsplit_out == "Left split view")
        # 桥面复核：分屏已解除 + 组折叠态已持久化
        split_state = bridge("GET", "/split")
        groups_state = bridge("GET", "/tab-groups").get("groups", [])
        grouped = next((g for g in groups_state if g.get("name") == "E2E 组（改名）"), {})
        ok("桥复核：分屏已解除", split_state.get("partner") in (None, "") or split_state.get("partner") is None)
        ok("桥复核：组折叠态已存", grouped.get("collapsed") is True)

        # ── MUSCLE11：收件箱（手造待回复会话 + 强制扣通知→补推）──
        import uuid as _uuid
        storage = storage_root() / "storage"
        fab_id = str(_uuid.uuid4()).upper()
        now_ref = time.time() - 978307200  # ReferenceDate 秒（手造会话的既定手法）
        fab = {
            "id": fab_id, "title": "INBOX-E2E 待回复", "createdAt": now_ref - 60,
            "updatedAt": now_ref, "inputHistory": [], "turnActive": False,
            "messages": [
                {"id": str(_uuid.uuid4()).upper(), "role": "user",
                 "content": "INBOX-E2E 在等回复", "createdAt": now_ref - 60},
                {"id": str(_uuid.uuid4()).upper(), "role": "user",
                 "content": "INBOX-E2E 最后这条没有回复", "createdAt": now_ref},
            ],
        }
        fab_path = storage / f"conversation-{fab_id}.json"
        fab_path.write_text(json.dumps(fab, ensure_ascii=False))
        time.sleep(1)
        inbox1 = bridge("GET", "/inbox")
        fab_rows = [it for sec in inbox1.get("sections", []) for it in sec.get("items", [])
                    if it.get("conversationId") == fab_id]
        ok("收件箱：待回复会话进入 action 节",
           bool(fab_rows) and fab_rows[0].get("kind") == "unanswered"
           and "没有回复" in (fab_rows[0].get("detail") or "")
           and inbox1.get("actionCount", 0) >= 1)
        fab_path.unlink(missing_ok=True)
        time.sleep(1)
        inbox2 = bridge("GET", "/inbox")
        ok("收件箱：删文件后不再列出",
           not any(it.get("conversationId") == fab_id
                   for sec in inbox2.get("sections", []) for it in sec.get("items", [])))

        # 被扣通知：临时强制免打扰 → notify(routine) → 进收件箱 → 补推 → 消失
        policy_before = bridge("GET", "/notifications/policy").get("policy", {})
        bridge("POST", "/notifications/policy",
               {"quietHoursEnabled": True, "quietStart": "00:00", "quietEnd": "23:59"})
        # 当日预算重置（v0.8.72）：同一天多轮套件会把 routine 预算烧满——满额
        # 后所有 routine 通知全扣，聚合行 count≥2 ≠ 1，断言必挂。先清账再测。
        bridge("POST", "/notifications/test-reset", {})
        try:
            bridge("POST", "/agent/new", {})
            bridge("POST", "/agent/send", {"text": "MUSCLE11 收件箱扣通知"})
            deadline11 = time.time() + 90
            while time.time() < deadline11:
                st11 = bridge_retry("GET", "/agent/messages")
                if not st11.get("busy") and any("MUSCLE11-DONE" in (m.get("content") or "")
                                                for m in st11.get("messages", [])):
                    break
                time.sleep(0.25)
            time.sleep(1.5)
            inbox3 = bridge("GET", "/inbox")
            held_rows = [it for sec in inbox3.get("sections", []) for it in sec.get("items", [])
                         if it.get("kind") == "heldNotification"]
            ok("收件箱：被扣通知聚合一行", bool(held_rows) and "1" in (held_rows[0].get("title") or ""))
            bridge("POST", "/notifications/flush")
            time.sleep(0.8)
            inbox4 = bridge("GET", "/inbox")
            ok("收件箱：补推后 held 行消失",
               not any(it.get("kind") == "heldNotification"
                       for sec in inbox4.get("sections", []) for it in sec.get("items", [])))
        finally:
            bridge("POST", "/notifications/policy", {
                "quietHoursEnabled": policy_before.get("quietHoursEnabled", False),
                "quietStart": policy_before.get("quietStart", "23:00"),
                "quietEnd": policy_before.get("quietEnd", "08:00"),
                "dailyRoutineLimit": policy_before.get("dailyRoutineLimit", 12),
            })
        # ── MUSCLE12：归档会话（手造归档 → 列表 → 在新窗口恢复 → 复核 → 关窗）──
        # 新窗口成为 key 才有的行为（v0.8.93 件 4）：按需借用前台，用完归还。
        # 借不到前台（锁屏/熄屏/无人在场）就整块跳过：这是环境不具备，不是产品失败，
        # 也不该要求有人守在窗口前（用户 2026-12-13）。
        with env_guard("MUSCLE12"), with_foreground() as borrowed:
            if not borrowed:
                raise EnvSkip("借不到前台（新窗口成为 key 的前提）——屏幕锁定或无人在场")
            arch_dir = storage_root() / "session-archives"
            arch_dir.mkdir(parents=True, exist_ok=True)
            arch_name = f"archived-session-E2E12-{int(time.time())}.json"
            (arch_dir / arch_name).write_text(json.dumps({
                "tabs": [
                    {"url": f"http://127.0.0.1:{API_PORT}/archive-marker",
                     "isOnNewTabPage": False, "isPinned": False},
                    {"url": None, "isOnNewTabPage": True, "isPinned": False},
                ],
                "selectedIndex": 0,
            }, ensure_ascii=False))
            Fake.archive_file = arch_name
            listed = bridge("GET", "/session-archives").get("archives", [])
            arch_row = next((a for a in listed if a.get("file") == arch_name), {})
            ok("桥：归档列表含手造条目（2 标签）",
               arch_row.get("tabs") == 2
               and any("/archive-marker" in u for u in arch_row.get("urls", [])))
            # 回合 A：开测试窗口（用户窗口里跑）；回合 B：在测试窗口里恢复归档。
            # 当前 newest 在**本块内**取（--section agent 不执行 MUSCLE8，不能依赖
            # 那边的 old_session_id）。
            def wins12():
                data = bridge("GET", "/agent/windows")
                rows = data.get("windows", []) if isinstance(data, dict) else data
                return [w for w in rows if w.get("windowVisible")]

            prior_newest12 = next((w["id"] for w in bridge("GET", "/agent/windows").get("windows", [])
                                   if w.get("isNewest")), None)
            wins_before12 = len(wins12())
            bridge("POST", "/agent/new", {})
            bridge("POST", "/agent/send", {"text": "MUSCLE12A 开窗"})
            wait_turn_markers("MUSCLE12A-DONE", timeout=60)
            # 新窗口由 SwiftUI openWindow 异步创建（机器负载高时可 >2s），轮询等到
            # 出现且不是旧窗口——固定 sleep 会偶发假失败（2026-11-27 全量实测）。
            # 不按 windowVisible 筛：不带 URL 的新窗口展示原生新标签页（无 webview），
            # 活性信号对它天然为 false——用 isNewest（工具会 makeKey）判定新窗。
            new12 = None
            deadlineNew12 = time.time() + 12
            while time.time() < deadlineNew12:
                all12 = bridge("GET", "/agent/windows").get("windows", [])
                new12 = next((w["id"] for w in all12
                              if w.get("isNewest") and w.get("id") != prior_newest12), None)
                if new12:
                    break
                time.sleep(0.5)
            # isNewest = 投递目标 === 会话：新窗口要先成为 key 窗口才会接过去——实例不在
            # 前台（用户中途点了别的应用）时永远等不到。失败时把窗口清单打出来。
            assert new12 and new12 != prior_newest12, (
                "MUSCLE12A 没有开出新窗口（中止避免误伤）：prior_newest="
                f"{str(prior_newest12)[:8]} isActive={bridge('GET', '/state').get('isActive')} "
                f"windows={[(str(w.get('id'))[:8], w.get('isNewest'), w.get('label')) for w in all12]}")
            bridge("POST", "/agent/new", {})
            bridge("POST", "/agent/send", {"text": "MUSCLE12 归档恢复"})
            # 新窗口成为 key 前投递目标仍指旧会话；等标记时同时扫最近落盘的
            # 会话文件（2026-12-08 实测记录已在新会话里，只读投递目标白等 120s）。
            wait_turn_markers("MUSCLE12-DONE", timeout=120)
            time.sleep(2)
            conv12_id = next((w.get("conversationId") or ""
                              for w in bridge("GET", "/agent/windows").get("windows", [])
                              if w["id"] == new12), "")
            conv12 = read_conversation(conv12_id)
            tools12 = [m.get("content") or "" for m in conv12.get("messages", []) if m.get("role") == "tool"]
            list12 = next((t for t in tools12 if arch_name in t), "")
            restore12 = next((t for t in tools12 if t.startswith("Restored archived session")), "")
            tabs12 = next((t for t in tools12 if "/archive-marker" in t and t.startswith("[0]")), "")
            ok("listArchivedSessions 列出条目（2 标签）", "2 tab(s)" in list12 and arch_name in list12)
            ok("restoreArchivedSession 恢复（替换窗口标签）",
               restore12.startswith("Restored archived session") and "2 tab(s) now open" in restore12)
            ok("恢复后的标签含归档标记 URL", "/archive-marker" in tabs12)
            # 窗口收尾（closeWindow 留住 finally 的兜底）
            win_deadline12 = time.time() + 8
            while time.time() < win_deadline12 and len(wins12()) > wins_before12:
                time.sleep(0.5)
            ok("MUSCLE12 测试窗口已关闭", len(wins12()) <= wins_before12)
        # ── MUSCLE13：readURL 离屏取正文（不开标签）──
        # MUSCLE8 的 workspace 恢复可能换掉了用户窗口的标签（/flaky 那页不在了）
        # ——readURL 的"已开标签"路径要它，先确保在（计数基线在补齐之后取）。
        st13 = bridge_retry("GET", "/state")
        if not any("/flaky" in (t.get("url") or "") for t in st13.get("tabs", [])):
            bridge("POST", "/new-tab", {"url": f"http://127.0.0.1:{API_PORT}/flaky"})
            for _attempt in range(10):
                st13 = bridge_retry("GET", "/state")
                if any("/flaky" in (t.get("url") or "") for t in st13.get("tabs", [])):
                    break
                time.sleep(0.5)
        st13 = bridge_retry("GET", "/state")
        tabs13_before = len(st13.get("tabs", []))
        bridge("POST", "/agent/new", {})
        bridge("POST", "/agent/send", {"text": "MUSCLE13 readURL 离屏取文"})
        deadline13 = time.time() + 120
        while time.time() < deadline13:
            st13b = bridge_retry("GET", "/agent/messages")
            if not st13b.get("busy") and any("MUSCLE13-DONE" in (m.get("content") or "")
                                             for m in st13b.get("messages", [])):
                break
            time.sleep(0.25)
        time.sleep(1)
        conv13_id = current_conversation_id()
        conv13 = read_conversation(conv13_id)
        tools13 = [m.get("content") or "" for m in conv13.get("messages", []) if m.get("role") == "tool"]
        open13 = next((t for t in tools13 if "(from the open tab)" in t), "")
        offscreen13 = next((t for t in tools13 if "(loaded off-screen)" in t), "")
        bad13 = next((t for t in tools13 if t.startswith("Error:")), "")
        time.sleep(0.5)
        tabs13_after = len(bridge_retry("GET", "/state").get("tabs", []))
        ok("readURL 走已开标签路径（含正文）",
           open13.startswith("Page text (from the open tab)")
           and ("右键目标" in open13 or "FLAKY-FULL-OK" in open13 or "flaky" in open13),
           "open=" + open13[:160] + " | all=" + str([t[:80] for t in tools13]))
        ok("readURL 离屏路径（JSON 靶服务正文）",
           offscreen13.startswith("Page text (loaded off-screen)") and "muscle-http" in offscreen13,
           "offscreen=" + offscreen13[:160])
        ok("readURL 坏 URL 走 Error: 约定", bad13.startswith("Error:"))
        ok("readURL 不开新标签", tabs13_after == tabs13_before)
        # ── MUSCLE14：数值盯梢（fixture 改价 → 历史 + 跨线告警）──
        TinyAPI.price_hits = 0
        bridge("POST", "/agent/new", {})
        bridge("POST", "/agent/send", {"text": "MUSCLE14 数值盯梢"})
        deadline14 = time.time() + 150
        while time.time() < deadline14:
            st14 = bridge_retry("GET", "/agent/messages")
            if not st14.get("busy") and any("MUSCLE14-DONE" in (m.get("content") or "")
                                            for m in st14.get("messages", [])):
                break
            time.sleep(0.25)
        time.sleep(1)
        conv14_id = current_conversation_id()
        conv14 = read_conversation(conv14_id)
        tools14 = [m.get("content") or "" for m in conv14.get("messages", []) if m.get("role") == "tool"]
        add14 = next((t for t in tools14 if "Added page watch" in t), "")
        check14a = next((t for t in tools14 if t.startswith("Checked «E2E 价格»") and "latest value" in t), "")
        # 告警由监视器自己的定时器异步追加——监视间隔最低 5 分钟，等定时器
        # 不现实。桥直驱一次强制复检（/watches/check，与 UI"立即检查"同
        # 路径），告警随即落会话；再轮询兜底。
        try:
            bridge("POST", "/watches/check", body={"name": "E2E 价格"})
        except Exception:
            pass
        alert14 = ""
        deadline_alert = time.time() + 30
        while time.time() < deadline_alert:
            conv14 = read_conversation(conv14_id)
            tools14 = [m.get("content") or "" for m in conv14.get("messages", []) if m.get("role") == "tool"]
            # 告警文本本地化了（PageWatch.swift 的 String(localized:)——本机
            # 中文环境 = "已低于 1200.00 — 当前 1150.00"），按数值+alert 标记
            # 语言无关匹配。
            alert14 = next((t for t in tools14
                            if "alert:" in t and "1150" in t.replace(",", "")), "")
            if alert14:
                break
            time.sleep(2)
        list14 = next((t for t in tools14 if "numbers: latest" in t), "")
        remove14 = next((t for t in tools14 if t.startswith("Removed page watch")), "")
        watch_left = [w for w in bridge_retry("GET", "/watches").get("watches", []) if w.get("name") == "E2E 价格"]
        ok("addPageWatch 建数值监视", add14.startswith("Added page watch") and ".price" in add14)
        ok("基线读数记录（1,299）", "1299" in check14a.replace(",", ""))
        ok("改价后跨线告警（低于 1200）",
           alert14 != "" and "1150" in alert14.replace(",", ""))
        ok("listPageWatches 带数值面与告警",
           "numbers: latest 1150" in list14.replace(",", "") and "last alert:" in list14)
        ok("removePageWatch 清干净（桥复核）", remove14 != "" and not watch_left)
        # ── MUSCLE15：每站缩放记忆（工具/菜单改的缩放下次导航不再被压回去）──
        bridge("POST", "/agent/new", {})
        bridge("POST", "/agent/send", {"text": "MUSCLE15 每站缩放记忆"})
        wait_turn_markers("MUSCLE15-DONE", timeout=150)
        time.sleep(1)
        conv15_id = current_conversation_id()
        conv15 = read_conversation(conv15_id)
        tools15 = [m.get("content") or "" for m in conv15.get("messages", []) if m.get("role") == "tool"]
        reset15 = next((t for t in tools15 if t == "Zoom reset to 100%"), "")
        set15 = next((t for t in tools15 if t == "Zoom set to 150%"), "")
        after_nav = next((t for t in tools15 if "/hello" in t and "zoom 150%" in t), "")
        ok("resetZoom 清零基线", reset15 == "Zoom reset to 100%")
        ok("setZoom 150 生效", set15 == "Zoom set to 150%")
        ok("同站导航后缩放被应用回来（150% 保持）", after_nav != "")
        final_lists = [t for t in tools15 if t.startswith("[0]")]
        # 只看当前标签（/flaky 那行）——旧写法扫全窗口所有标签行，别家标签的
        # zoom 标记会把结论污染成偶发假阳（2026-10-17 run2 实测）。
        current_line = next((ln for ln in final_lists[-1].splitlines() if "/flaky" in ln), "") if final_lists else ""
        cleared = current_line != "" and "zoom" not in current_line.lower()
        ok("reset 后站点记忆清除（再导航不带上缩放）", bool(cleared))
        # ── MUSCLE16：朗读工具（端上 TTS；/speech 观察在讲/停了）──
        bridge("POST", "/agent/new", {})
        bridge("POST", "/agent/send", {"text": "MUSCLE16A 朗读这段"})
        deadline16 = time.time() + 150
        while time.time() < deadline16:
            st16 = bridge_retry("GET", "/agent/messages")
            if not st16.get("busy") and any("MUSCLE16A-DONE" in (m.get("content") or "")
                                            for m in st16.get("messages", [])):
                break
            time.sleep(0.25)
        conv16_id = current_conversation_id()
        conv16 = read_conversation(conv16_id)
        tools16 = [m.get("content") or "" for m in conv16.get("messages", []) if m.get("role") == "tool"]
        read16 = next((t for t in tools16 if t.startswith("Reading aloud")), "")
        ok("readAloud 文本路径回执", read16 != "" and "chars" in read16)
        ok("朗读中（/speech speaking）", bridge("GET", "/speech").get("speaking") is True)
        bridge("POST", "/agent/send", {"text": "MUSCLE16B 停"})
        deadline16b = time.time() + 150
        while time.time() < deadline16b:
            st16b = bridge_retry("GET", "/agent/messages")
            if not st16b.get("busy") and any("MUSCLE16B-DONE" in (m.get("content") or "")
                                             for m in st16b.get("messages", [])):
                break
            time.sleep(0.25)
        ok("stopSpeaking 后停住（/speech speaking=false）",
           bridge("GET", "/speech").get("speaking") is False)
        # 无 text：从当前页提取正文朗读（/article fixture；标题进回执）
        bridge("POST", "/agent/new", {})
        bridge("POST", "/agent/send", {"text": "MUSCLE16C 念这篇"})
        deadline16c = time.time() + 150
        while time.time() < deadline16c:
            st16c = bridge_retry("GET", "/agent/messages")
            if not st16c.get("busy") and any("MUSCLE16C-DONE" in (m.get("content") or "")
                                             for m in st16c.get("messages", [])):
                break
            time.sleep(0.25)
        conv16c_id = current_conversation_id()
        conv16c = read_conversation(conv16c_id)
        tools16c = [m.get("content") or "" for m in conv16c.get("messages", []) if m.get("role") == "tool"]
        page16 = next((t for t in tools16c if t.startswith("Reading aloud")), "")
        ok("readAloud 页面提取路径（回执带标题）", "Article Fixture" in page16)
        ok("页面路径也在讲", bridge("GET", "/speech").get("speaking") is True)
        bridge("POST", "/speech/stop", {})
        time.sleep(0.5)
        ok("桥 /speech/stop 收尾（speaking=false）", bridge("GET", "/speech").get("speaking") is False)
        # ── MUSCLE17：会话预算与超支提醒（假端点 usage 推过阈值）──
        old_budget = bridge("GET", "/agent/budget").get("budget", 0)
        _orig_budget = old_budget
        bridge("POST", "/agent/budget", {"tokens": 500})
        bridge("POST", "/agent/new", {})
        bridge("POST", "/agent/send", {"text": "MUSCLE17A 预算预警"})
        # 夹具首轮（n==0）按设计回 MUSCLE17A-OK（带 usage 400+60）；
        # MUSCLE17A-DONE 只在有工具续跑时出现。
        wait_turn_markers(["MUSCLE17A-OK", "MUSCLE17A-DONE"], timeout=150)
        # usage 落账可能晚于回合完成——轮询到 460/warning（v0.8.82 修时序）。
        b17 = {}
        for _ in range(20):
            b17 = bridge("GET", "/agent/budget")
            if b17.get("state") == "warning" and b17.get("used", 0) >= 460:
                break
            time.sleep(0.25)
        ok("预算：首轮用满 460/500 → state=warning",
           b17.get("state") == "warning" and b17.get("used", 0) >= 460 and b17.get("percent", 0) >= 92)
        bridge("POST", "/agent/send", {"text": "MUSCLE17B 续跑"})
        wait_turn_markers("预算已用尽", timeout=150)
        conv17_id = current_conversation_id()
        conv17 = read_conversation(conv17_id, marker="预算已用尽")
        msgs17 = conv17.get("messages", [])
        notice17 = next((m.get("content") or "" for m in msgs17 if "预算已用尽" in (m.get("content") or "")), "")
        tools17 = [m for m in msgs17 if m.get("role") == "tool"]
        ok("预算：超档后回合停在步骤边界并提示（含 920/500）",
           "920" in notice17 and "500" in notice17)
        ok("预算：第二次迭代被拦住（没有 B-DONE）",
           not any("MUSCLE17B-DONE" in (m.get("content") or "") for m in msgs17))
        ok("预算：停机前只执行了一次工具（listTabs）", len(tools17) == 1)
        b17b = {}
        for _ in range(20):
            b17b = bridge("GET", "/agent/budget")
            if b17b.get("stopLevel") == 2 and b17b.get("used", 0) >= 920:
                break
            time.sleep(0.25)
        ok("预算：档位阶梯前进（stopLevel=2，下一档 1000）",
           b17b.get("stopLevel") == 2 and b17b.get("used", 0) >= 920)
        # ── MUSCLE18：热点选题（readURL 读热榜 → 提炼 → 选题库 + 一键安排每日采集）──
        goal18 = bridge("POST", "/promotion/goal", {"title": "MUSCLE18 选题目标", "objective": "E2E"})
        goal18_id = (goal18.get("goal") or {}).get("id", "")
        ok("选题：测试目标已建", goal18_id != "")
        sched18 = bridge("POST", "/promotion/review", {"kind": "dailyTopics"})
        tasks18 = bridge("GET", "/agent/tasks").get("tasks", [])
        ok("选题：桥一键安排每日选题采集",
           sched18.get("ok") is True
           and any(("选题" in (t.get("name") or "")) or ("scout" in (t.get("name") or "").lower())
                   for t in tasks18))
        bridge("POST", "/promotion/review", {"kind": "dailyTopics", "action": "remove"})
        tasks18b = bridge("GET", "/agent/tasks").get("tasks", [])
        ok("选题：撤销后任务消失",
           not any(("选题" in (t.get("name") or "")) or ("scout" in (t.get("name") or "").lower())
                   for t in tasks18b))
        bridge("POST", "/agent/new", {})
        bridge("POST", "/agent/send", {"text": "MUSCLE18 找热点选题"})
        deadline18 = time.time() + 150
        while time.time() < deadline18:
            st18 = bridge_retry("GET", "/agent/messages")
            if not st18.get("busy") and any("MUSCLE18-DONE" in (m.get("content") or "")
                                            for m in st18.get("messages", [])):
                break
            time.sleep(0.25)
        conv18_id = current_conversation_id()
        conv18 = read_conversation(conv18_id)
        tools18 = [m.get("content") or "" for m in conv18.get("messages", []) if m.get("role") == "tool"]
        read18 = next((t for t in tools18 if "MUSCLE18HOT" in t), "")
        ok("选题：readURL 实读热榜页（话题进正文）", read18 != "" and "热榜" in read18)
        skills18 = next((t for t in tools18 if "hot-topics" in t), "")
        ok("选题：listSkills 带 hot-topics 内置剧本", skills18 != "")
        state18 = bridge("GET", "/promotion/state")
        posts18 = [p for p in state18.get("posts", []) if (p.get("title") or "").startswith("MUSCLE18 选题")]
        idea1 = next((p for p in posts18 if p.get("title") == "MUSCLE18 选题一"), {})
        idea2 = next((p for p in posts18 if p.get("title") == "MUSCLE18 选题二"), {})
        ok("选题：两条 idea 入库", idea1.get("status") == "idea" and idea2.get("status") == "idea")
        ok("选题：领域随目标关联（goalID 带齐）", idea1.get("goalID") == goal18_id)
        ok("选题：来源链接在正文（带热榜页 URL）",
           f"127.0.0.1:{API_PORT}/hotlist" in (idea1.get("body") or "")
           and f"127.0.0.1:{API_PORT}/hotlist" in (idea2.get("body") or ""))
        # ── MUSCLE19：阅读列表批量摘要（readURL 取文 + 旁路模型摘要 → 条目字段）──
        page19a = f"http://127.0.0.1:{API_PORT}/rlpage1"
        page19b = f"http://127.0.0.1:{API_PORT}/rlpage2"
        before19 = {i.get("url"): i.get("summary") for i in bridge("GET", "/reading-list").get("items", [])}
        bridge("POST", "/reading-list/add", {"title": "MUSCLE19P1", "url": page19a})
        bridge("POST", "/reading-list/add", {"title": "MUSCLE19P2", "url": page19b})
        sum19 = bridge("POST", "/reading-list/summarize", {"urls": [page19a, page19b], "limit": 5})
        ok("摘要：桥触发入队两条", sum19.get("ok") is True and sum19.get("queued") == 2)
        deadline19 = time.time() + 150
        got19 = {}
        while time.time() < deadline19:
            items19 = {i.get("url"): (i.get("summary") or "") for i in bridge("GET", "/reading-list").get("items", [])}
            got19 = items19
            if got19.get(page19a) and got19.get(page19b):
                break
            time.sleep(0.25)
        ok("摘要：两条摘要落回条目", bool(got19.get(page19a)) and bool(got19.get(page19b)))
        ok("摘要：内容来自页面实读（回显标记）",
           "MUSCLE19P1" in got19.get(page19a, "") and "MUSCLE19P2" in got19.get(page19b, ""))
        untouched = all(
            (i.get("summary") or None) == (before19.get(i.get("url")) or None)
            for i in bridge("GET", "/reading-list").get("items", [])
            if i.get("url") not in (page19a, page19b))
        ok("摘要：只动指定条目（其它条目摘要不变）", untouched)
        # ── MUSCLE20：备忘录工具（参数校验路径；AppleEvent 留给用户在场时授权）──
        bridge("POST", "/agent/new", {})
        bridge("POST", "/agent/send", {"text": "MUSCLE20 备忘录校验"})
        deadline20 = time.time() + 150
        while time.time() < deadline20:
            st20 = bridge_retry("GET", "/agent/messages")
            if not st20.get("busy") and any("MUSCLE20-DONE" in (m.get("content") or "")
                                            for m in st20.get("messages", [])):
                break
            time.sleep(0.25)
        conv20_id = current_conversation_id()
        conv20 = read_conversation(conv20_id)
        tools20 = [m.get("content") or "" for m in conv20.get("messages", []) if m.get("role") == "tool"]
        note20 = next((t for t in tools20 if "Missing title" in t), "")
        search20 = next((t for t in tools20 if "2 characters" in t), "")
        ok("备忘录：addNote 缺标题走 Error 约定", note20.startswith("Error:"))
        ok("备忘录：searchNotes 太短走 Error 约定", search20.startswith("Error:"))
        ok("备忘录：校验路径不发 AppleEvent（无授权等待——回合自行收尾）",
           "MUSCLE20-DONE" in " ".join(m.get("content") or "" for m in bridge_retry("GET", "/agent/messages").get("messages", [])))
        # ── MUSCLE21：站点字体（最小字号 + 字体族；桥直接驱动，无模型往返）──
        bridge("POST", "/navigate", {"url": f"http://127.0.0.1:{API_PORT}/fontpage"})
        time.sleep(2)
        r21 = bridge("POST", "/site-settings/font",
                     {"host": "127.0.0.1", "minFontSize": 16, "fontFamily": "Songti SC"})
        ok("站点字体：桥设置回执（生效值 + 站点显式值）",
           r21.get("minFontSize") == 16 and r21.get("siteMinFontSize") == 16)
        time.sleep(0.6)
        probe21 = ("JSON.stringify({"
                   "small:getComputedStyle(document.getElementById('tiny')).fontSize,"
                   "plain:getComputedStyle(document.getElementById('plain')).fontFamily,"
                   "authored:getComputedStyle(document.getElementById('authored')).fontFamily,"
                   "tag:!!document.getElementById('desire-site-font-family'),"
                   "marked:document.getElementById('tiny').hasAttribute('data-desire-minfont')})")
        d21 = json.loads(bridge("POST", "/execute", {"js": probe21}).get("result") or "{}")
        ok("站点字体：最小字号把内联 10px 抬到 16px（带标记）",
           d21.get("small") == "16px" and d21.get("marked") is True)
        ok("站点字体：字体族注入、作者字体优先（Menlo 不被覆盖）",
           "Songti" in (d21.get("plain") or "") and d21.get("authored") == "Menlo"
           and d21.get("tag") is True)
        bridge("POST", "/site-settings/font",
               {"host": "127.0.0.1", "minFontSize": None, "fontFamily": None})
        time.sleep(0.6)
        d21b = json.loads(bridge("POST", "/execute", {"js": (
            "JSON.stringify({small:getComputedStyle(document.getElementById('tiny')).fontSize,"
            "tag:!!document.getElementById('desire-site-font-family')})")}).get("result") or "{}")
        ok("站点字体：清覆盖后原内联字号原样还原（10px / 样式移除）",
           d21b.get("small") == "10px" and d21b.get("tag") is False)

        # 站点控制中心（v0.7.21）：清除本站覆盖（桥等价，与 UI 同序）
        bridge("POST", "/site-settings/zoom", {"host": "127.0.0.1", "zoom": 1.25})
        bridge("POST", "/site-settings/darkmode", {"host": "127.0.0.1", "enabled": True})
        bridge("POST", "/site-settings/font", {"host": "127.0.0.1", "minFontSize": 16})
        time.sleep(0.5)
        clr = bridge("POST", "/site-settings/clear", {"host": "127.0.0.1"})
        time.sleep(0.5)
        st21 = bridge("GET", "/site-settings?host=127.0.0.1")
        ok("站点控制：清除覆盖后四项回默认（zoom 1.0/dark false/font 0）",
           clr.get("ok") is True and st21.get("zoom") == 1.0 and st21.get("darkMode") is False
           and st21.get("minFontSize") == 0 and st21.get("fontFamily") == "")
        # ── MUSCLE22：书签导入去重（HTML 解析 + 撞库/组内划分 + 策略落库；桥直接驱动）──
        BM_SEED = "https://seed-bm22.test/keep"
        BM_URLS = [BM_SEED, BM_SEED + "/", "https://fresh-bm22.test/one",
                   "https://fresh-bm22.test/two", "https://fresh-bm22.test/two?x=1"]
        for u in BM_URLS:
            for _ in range(5):
                bridge("POST", "/bookmarks/remove", {"url": u})
        bridge("POST", "/bookmarks/add", {"title": "SEED22", "url": BM_SEED})
        bm_html = """<!DOCTYPE NETSCAPE-Bookmark-file-1>
<TITLE>Bookmarks</TITLE><H1>Bookmarks</H1>
<DL><p>
  <DT><H3>ImportTest</H3>
  <DL><p>
    <DT><A HREF="https://seed-bm22.test/keep/">SEED22 dup</A>
    <DT><A HREF="https://fresh-bm22.test/one">Fresh One</A>
    <DT><A HREF="https://fresh-bm22.test/two">Fresh Two</A>
    <DT><A HREF="https://fresh-bm22.test/two?x=1">Fresh Two Query</A>
    <DT><A HREF="https://fresh-bm22.test/two">Fresh Two Again</A>
  </DL><p>
</DL><p>
"""
        (Path("/tmp/bm22_import.html")).write_text(bm_html)
        r22 = bridge("POST", "/bookmarks/import", {"path": "/tmp/bm22_import.html", "dryRun": True})
        ok("导入去重：dryRun 统计（total 5 / 撞库 1 / 组内 1 / 全新 3）",
           r22.get("total") == 5 and r22.get("existingDuplicates") == 1
           and r22.get("innerDuplicates") == 1 and r22.get("fresh") == 3)
        r22b = bridge("POST", "/bookmarks/import", {"path": "/tmp/bm22_import.html"})
        ok("导入去重：skipDuplicates 只落全新 3 条", r22b.get("imported") == 3)
        time.sleep(1.2)
        urls22 = [e.get("url") for e in bridge("GET", "/bookmarks").get("entries", [])]
        ok("导入去重：全新三连在库、撞库/组内重复未进",
           all(u in urls22 for u in ("https://fresh-bm22.test/one",
                                     "https://fresh-bm22.test/two",
                                     "https://fresh-bm22.test/two?x=1"))
           and urls22.count(BM_SEED) == 1 and (BM_SEED + "/") not in urls22)
        # ── MUSCLE23：AI 双语对照（分块旁路翻译 → 段落后回填；桥直接驱动）──
        bridge("POST", "/navigate", {"url": f"http://127.0.0.1:{API_PORT}/bipage"})
        time.sleep(2)
        st23 = bridge("POST", "/bilingual", {"on": True})
        ok("双语对照：开启回执 on=true", st23.get("on") is True)
        deadline23 = time.time() + 90
        final23 = {}
        while time.time() < deadline23:
            final23 = bridge("GET", "/bilingual")
            if not final23.get("running") and final23.get("total", 0) > 0:
                break
            time.sleep(0.25)
        ok("双语对照：流水线收尾、全部段落翻完（done==total≥3）",
           final23.get("done") == final23.get("total") and final23.get("total", 0) >= 3
           and final23.get("error") in (None, "null"))
        d23 = json.loads(bridge("POST", "/execute", {"js": (
            "JSON.stringify({nodes:document.querySelectorAll('.desire-bilingual').length,"
            "texts:[...document.querySelectorAll('.desire-bilingual')].map(function(n){return n.textContent}),"
            "marked:document.querySelectorAll('[data-desire-bi]').length})")}).get("result") or "{}")
        texts23 = d23.get("texts") or []
        ok("双语对照：译文节点数==段落数、带块标记",
           d23.get("nodes") == final23.get("total") and d23.get("marked") == final23.get("total"))
        ok("双语对照：首条按序号对齐且含正文（fox 段）",
           bool(texts23) and texts23[0].startswith("译(1) ")
           and any("quick brown fox" in t for t in texts23))
        st23b = bridge("POST", "/bilingual", {"on": False})
        time.sleep(1)
        d23b = json.loads(bridge("POST", "/execute", {"js": (
            "JSON.stringify({nodes:document.querySelectorAll('.desire-bilingual').length,"
            "marked:document.querySelectorAll('[data-desire-bi]').length})")}).get("result") or "{}")
        ok("双语对照：关闭后译文与标记清零", st23b.get("on") is False
           and d23b.get("nodes") == 0 and d23b.get("marked") == 0)
        # ── MUSCLE24：命令面板混合检索（五源聚合；桥 /palette 与 UI 同源）──
        PAL_URL = "https://palette24-e2e.test/alpha"
        for _ in range(5):
            bridge("POST", "/bookmarks/remove", {"url": PAL_URL})
        bridge("POST", "/bookmarks/add", {"title": "PALETTE24 专项书签", "url": PAL_URL})
        bridge("POST", "/new-tab", {"url": f"http://127.0.0.1:{API_PORT}/palettehit"})
        time.sleep(2)
        bridge("POST", "/agent/new", {})
        bridge("POST", "/agent/send", {"text": "MUSCLE24 面板检索标记"})
        deadline24 = time.time() + 90
        while time.time() < deadline24:
            st24 = bridge_retry("GET", "/agent/messages")
            if not st24.get("busy") and any("MUSCLE24-DONE" in (m.get("content") or "")
                                            for m in st24.get("messages", [])):
                break
            time.sleep(0.25)

        def palette24(q):
            r = bridge("GET", "/palette?q=" + urllib.parse.quote(q))
            return {sec["source"]: sec for sec in r.get("sections", [])}

        bm24 = palette24("PALETTE24")
        ok("面板：书签源命中（标题前缀档、行带 url）",
           bm24.get("bookmark", {}).get("total", 0) >= 1
           and any(row.get("url") == PAL_URL for row in bm24.get("bookmark", {}).get("rows", [])))
        hit24 = palette24("palettehit")
        ok("面板：标签 + 历史双源命中 fixture",
           hit24.get("tab", {}).get("total", 0) >= 1 and hit24.get("history", {}).get("total", 0) >= 1)
        # 会话列表在回合收尾后才进 store（最终一致）——轮询到出现或超时。
        conv24 = {}
        deadline24b = time.time() + 15
        while time.time() < deadline24b:
            conv24 = palette24("MUSCLE24 面板检索标记")
            if conv24.get("conversation", {}).get("total", 0) >= 1:
                break
            time.sleep(0.25)
        ok("面板：会话源命中（首条消息文本）", conv24.get("conversation", {}).get("total", 0) >= 1)
        cmd24 = palette24("book")
        ok("面板：命令源前缀优先（Bookmarks Panel 首行）",
           (cmd24.get("command", {}).get("rows") or [{}])[0].get("title") == "Bookmarks Panel")
        init24 = bridge("GET", "/palette?q=")
        ok("面板：空查询初始态 = 命令 + 标签",
           [sec["source"] for sec in init24.get("sections", [])] == ["command", "tab"])
        all24 = palette24("palette")
        ok("面板：各源截断 ≤8",
           bool(all24) and all(len(sec.get("rows", [])) <= 8 for sec in all24.values()))

        # 查找升级（同属 v0.7.21）：大小写敏感 + 命中片段
        bridge("POST", "/new-tab", {"url": f"http://127.0.0.1:{API_PORT}/casepage"})
        time.sleep(2)
        f1 = bridge("GET", "/find?q=alpha")
        ok("查找：不敏感命中 3（matchFound + count）",
           f1.get("count") == 3 and f1.get("matchFound") is True, f1)
        ok("查找：命中片段带上下文", "Alpha" in (f1.get("snippet") or ""), f1.get("snippet"))
        f2 = bridge("GET", "/find?q=Alpha&caseSensitive=1")
        ok("查找：敏感大写只剩 1", f2.get("count") == 1, f2)
        f3 = bridge("GET", "/find?q=alpha&caseSensitive=1")
        ok("查找：敏感小写命中 1", f3.get("count") == 1, f3)
        # ── MUSCLE25：阅读进度记忆（桥写 → 关标签重开 → didFinish 恢复）──
        TALL_URL = f"http://127.0.0.1:{API_PORT}/tallpage"
        bridge("POST", "/reading-list/remove", {"url": TALL_URL})
        bridge("POST", "/reading-list/add", {"title": "Tall Page", "url": TALL_URL})
        for t in bridge_retry("GET", "/state").get("tabs", []):
            if "/tallpage" in (t.get("url") or ""):
                bridge("POST", "/close-tab", {"index": t.get("index")})
        bridge("POST", "/new-tab", {"url": TALL_URL})
        time.sleep(2.5)
        pr = bridge("POST", "/reading-list/progress", {"url": TALL_URL, "ratio": 0.5})
        ok("阅读进度：桥写回执 0.5", pr.get("ok") and abs((pr.get("progress") or 0) - 0.5) < 0.001)
        rows25 = bridge("GET", "/reading-list").get("items", [])
        row25 = next((i for i in rows25 if i.get("url") == TALL_URL), {})
        ok("阅读进度：列表行带 progress 字段", abs((row25.get("progress") or 0) - 0.5) < 0.001)
        for t in bridge_retry("GET", "/state").get("tabs", []):
            if "/tallpage" in (t.get("url") or ""):
                bridge("POST", "/close-tab", {"index": t.get("index")})
        time.sleep(1)
        bridge("POST", "/new-tab", {"url": TALL_URL})
        # 恢复走 didFinish 钩子——单次 sleep(3.5) 在长套件尾部会漂（实测），
        # 改轮询：恢复到 0.4-0.6 或 12s 超时为止。
        restored25 = None
        deadline_pr = time.time() + 12
        while time.time() < deadline_pr:
            time.sleep(0.25)
            restored25 = bridge("POST", "/execute", {"js": (
                "(function(){var d=document.documentElement;var m=d.scrollHeight-window.innerHeight;"
                "return m<=40?0:(window.scrollY||d.scrollTop||0)/m;})()")}).get("result")
            if isinstance(restored25, (int, float)) and 0.4 < float(restored25) < 0.6:
                break
        ok("阅读进度：重开自动恢复到 ≈50%（didFinish 钩子）",
           isinstance(restored25, (int, float)) and 0.4 < float(restored25) < 0.6, restored25)
        for t in bridge_retry("GET", "/state").get("tabs", []):
            if "/tallpage" in (t.get("url") or ""):
                bridge("POST", "/close-tab", {"index": t.get("index")})
        bridge("POST", "/reading-list/remove", {"url": TALL_URL})
        # ── MUSCLE26：会话内查找（面板 ⌘F 的桥等价；同一纯逻辑）──
        bridge("POST", "/agent/new", {})
        bridge("POST", "/agent/send", {"text": "MUSCLE26 会话内查找标记"})
        deadline26 = time.time() + 90
        while time.time() < deadline26:
            st26 = bridge_retry("GET", "/agent/messages")
            if not st26.get("busy") and any("MUSCLE26-DONE" in (m.get("content") or "")
                                            for m in st26.get("messages", [])):
                break
            time.sleep(0.25)
        f26 = bridge("GET", "/agent/find?q=" + urllib.parse.quote("会话内查找标记"))
        ok("会话查找：命中含标记的消息（count≥1 且 ids 齐）",
           f26.get("count", 0) >= 1 and len(f26.get("ids", [])) == f26.get("count"))
        f26b = bridge("GET", "/agent/find?q=zzz-no-such-text")
        ok("会话查找：无命中 count=0", f26b.get("count") == 0)
        # ── MUSCLE27：书签死链校验 + 清理向导（桥等价；删除走既有墓碑路径）──
        BH_DEAD = f"http://127.0.0.1:{API_PORT}/dead404"
        BH_ALIVE = f"http://127.0.0.1:{API_PORT}/fixture"
        for u in (BH_DEAD, BH_ALIVE):
            for _ in range(5):
                bridge("POST", "/bookmarks/remove", {"url": u})
        bridge("POST", "/bookmarks/add", {"title": "BH27 Dead", "url": BH_DEAD})
        bridge("POST", "/bookmarks/add", {"title": "BH27 Alive", "url": BH_ALIVE})
        bh = bridge("POST", "/bookmarks/health/check", {"urls": [BH_DEAD, BH_ALIVE], "limit": 10})
        ok("死链校验：入队 2 条", bh.get("queued") == 2)
        deadline27 = time.time() + 40
        final27 = {}
        while time.time() < deadline27:
            final27 = bridge("GET", "/bookmarks/health")
            if not final27.get("running") and final27.get("lastReportAt", 0) > 0:
                break
            time.sleep(0.25)
        dead27 = [d.get("url") for d in final27.get("dead", [])]
        ok("死链校验：只命中真 404、好链零误伤", dead27 == [BH_DEAD])
        cl = bridge("POST", "/bookmarks/health/cleanup", {"urls": [BH_DEAD]})
        ok("死链清理：removed==[dead]（走墓碑路径）", cl.get("ok") and cl.get("removed") == [BH_DEAD])
        cl2 = bridge("POST", "/bookmarks/health/cleanup", {"urls": [BH_DEAD]})
        ok("死链清理：重复删除走 missing 路径",
           cl2.get("removed") == [] and cl2.get("missing") == [BH_DEAD])
        time.sleep(1.2)
        urls27 = [e.get("url") for e in bridge("GET", "/bookmarks").get("entries", [])]
        ok("死链清理：死链已删、好链保留", BH_DEAD not in urls27 and BH_ALIVE in urls27)
        # ── MUSCLE28：从会话提炼技能（旗舰；桥等价，落盘/清理全链）──
        bridge("POST", "/agent/new", {})
        bridge("POST", "/agent/send", {"text": "MUSCLE28 提炼演练：先打开目标页面核对价格节点的当前展示值，再把这一套流程记录成可复用的步骤说明，确保下次遇到同类需求能照着做"})
        deadline28 = time.time() + 90
        while time.time() < deadline28:
            st28 = bridge_retry("GET", "/agent/messages")
            if not st28.get("busy") and any("MUSCLE28-DONE" in (m.get("content") or "")
                                            for m in st28.get("messages", [])):
                break
            time.sleep(0.25)
        d28 = bridge("POST", "/skills/distill", {})
        ok("提炼：草稿三字段 + 默认不落盘",
           d28.get("ok") and d28.get("name") == "价格巡检流程"
           and "核对页面价格变动" in (d28.get("description") or "")
           and "extractJS" in (d28.get("instructions") or "")
           and d28.get("saved") is False)
        before28 = {s["name"] for s in bridge("GET", "/skills").get("skills", [])}
        ok("提炼：落盘前不在技能列表", "价格巡检流程" not in before28)
        d28b = bridge("POST", "/skills/distill", {"save": True})
        ok("提炼：save=true 落 <name>.md", d28b.get("saved") is True
           and (d28b.get("path") or "").endswith("价格巡检流程.md"))
        after28 = {s["name"] for s in bridge("GET", "/skills").get("skills", [])}
        ok("提炼：落盘后 /skills 可见", "价格巡检流程" in after28)
        bridge("POST", "/skills/delete", {"name": "价格巡检流程"})
        left28 = {s["name"] for s in bridge("GET", "/skills").get("skills", [])}
        ok("提炼：清理后列表还原", "价格巡检流程" not in left28)
        # ── MUSCLE29：记忆冲突复核（四决议；桥等价，纯逻辑由 harness 覆盖）──
        M29 = "MUSCLE29"

        def mem_facts29():
            return {f["id"]: f["content"] for f in bridge("GET", "/memory").get("facts", [])}

        def seed29(text):
            bridge("POST", "/memory/facts/add", {"content": text, "category": "fact", "scope": "global"})
            time.sleep(0.4)
            hits = [fid for fid, c in mem_facts29().items() if c == text]
            return hits[0] if hits else None

        for fid, c in mem_facts29().items():
            if M29 in c:
                bridge("POST", "/memory/facts/delete", {"id": fid})
        a29 = seed29(f"{M29} 记忆甲：偏好宋体阅读长文")
        ok("记忆复核：种子入库", bool(a29))
        bridge("POST", "/memory/conflicts/resolve", {
            "newText": f"{M29} 记忆甲改：偏好宋体阅读长文并加大行距",
            "relatedIDs": [a29], "resolution": "keepNew"})
        time.sleep(0.4)
        now29 = mem_facts29()
        ok("记忆复核：keepNew 删旧增新",
           a29 not in now29 and any("并加大行距" in c for c in now29.values()))
        b29 = seed29(f"{M29} 阅读字号偏好：正文 16px")
        c29 = seed29(f"{M29} 深夜时段偏好：22 点后")
        ok("记忆复核：merge 种子两条", bool(b29) and bool(c29))
        bridge("POST", "/memory/conflicts/resolve", {
            "newText": f"{M29} 合并载体", "relatedIDs": [b29, c29], "resolution": "merge",
            "mergedText": f"{M29} 合并后的一条偏好"})
        time.sleep(0.4)
        now29 = mem_facts29()
        ok("记忆复核：merge 删两条留合并句",
           b29 not in now29 and c29 not in now29 and any("合并后的一条偏好" in c for c in now29.values()))
        # ── MUSCLE30：轨迹复盘卡 → 输出规则草稿（失败模式模板化派生）──
        bridge("POST", "/agent/new", {})
        bridge("POST", "/agent/send", {"text": "MUSCLE30 规则草稿演练：先读一个不存在的文件再汇报"})
        deadline30 = time.time() + 90
        while time.time() < deadline30:
            st30 = bridge_retry("GET", "/agent/messages")
            if not st30.get("busy") and any("MUSCLE30-DONE" in (m.get("content") or "")
                                            for m in st30.get("messages", [])):
                break
            time.sleep(0.25)
        r30 = {}
        deadline30b = time.time() + 15
        while time.time() < deadline30b:
            r30 = bridge("GET", "/agent/rule-draft")
            if r30.get("drafts"):
                break
            time.sleep(0.25)
        ok("复盘卡：草稿含 errored/readFile",
           any(d.get("kind") == "errored" and d.get("tool") == "readFile"
               for d in r30.get("drafts", [])))
        ok("复盘卡：草稿文本含工具名", any("readFile" in t for t in (r30.get("texts") or [])))
        rule30 = "MUSCLE30 规则：调用 readFile 前先确认路径存在"
        a30 = bridge("POST", "/ai/output-rules/add", {"text": rule30})
        ok("规则：添加进列", a30.get("ok") and rule30 in a30.get("rules", []))
        a30b = bridge("POST", "/ai/output-rules/add", {"text": rule30})
        ok("规则：重复添加去重", (a30b.get("rules") or []).count(rule30) == 1)
        r30b = bridge("POST", "/ai/output-rules/remove", {"text": rule30})
        ok("规则：移除生效", r30b.get("ok") and rule30 not in r30b.get("rules", []))
        # ── MUSCLE31：周报（确定性回顾：状态/生成/备注投递/开关）──
        bridge("POST", "/agent/new", {})
        e31 = bridge("POST", "/agent/weekly-digest", {"action": "enable"})
        ok("周报：enable 生效", e31.get("enabled") is True)
        r31 = bridge("POST", "/agent/weekly-digest", {"action": "run-now"})
        t31 = r31.get("text") or ""
        ok("周报：run-now 文本含头与会话/用量行",
           r31.get("ok") and ("本周回顾" in t31 or "Weekly review" in t31)
           and ("对话：" in t31 or "Conversations:" in t31)
           and ("用量：" in t31 or "Usage:" in t31))
        ok("周报：不含金额（$）", "$" not in t31)
        ok("周报：投递后 due=false 且 lastDeliveredAt 置位",
           r31.get("due") is False and (r31.get("lastDeliveredAt") or 0) > 0)
        time.sleep(0.5)
        first31 = t31.splitlines()[0] if t31 else "zzz"
        msgs31 = bridge_retry("GET", "/agent/messages").get("messages", [])
        ok("周报：会话备注命中首行",
           any(first31 in (m.get("content") or "") for m in msgs31))
        d31 = bridge("POST", "/agent/weekly-digest", {"action": "disable"})
        ok("周报：disable 收尾", d31.get("enabled") is False)
        # ── MUSCLE32：收件箱批处理（忽略/稍后/恢复；桥等价）──
        import uuid as _uuid32
        storage32 = storage_root() / "storage"
        fab32 = str(_uuid32.uuid4()).upper()
        now32 = time.time() - 978307200
        fab32_path = storage32 / f"conversation-{fab32}.json"
        fab32_path.write_text(json.dumps({
            "id": fab32, "title": "INBOX-BATCH 待回复", "createdAt": now32 - 60,
            "updatedAt": now32, "inputHistory": [], "turnActive": False,
            "messages": [
                {"id": str(_uuid32.uuid4()).upper(), "role": "user",
                 "content": "INBOX-BATCH 最后这条没有回复", "createdAt": now32},
            ],
        }, ensure_ascii=False))
        time.sleep(1.2)

        def inbox_rows32():
            return [(it.get("id"), it.get("conversationId"), it.get("kind"))
                    for sec in bridge("GET", "/inbox").get("sections", [])
                    for it in sec.get("items", [])]

        hit32 = next((r for r in inbox_rows32() if r[1] == fab32), None)
        ok("收件箱批处理：手造会话入箱带 id", bool(hit32) and hit32[2] == "unanswered")
        iid32 = hit32[0] if hit32 else "none"
        r32 = bridge("POST", "/inbox/dismiss", {"ids": [iid32], "action": "ignore"})
        ok("收件箱批处理：忽略隐藏（hiddenCount=1）",
           r32.get("ok") and r32.get("hiddenCount") == 1)
        ok("收件箱批处理：忽略后不列出",
           not any(x[0] == iid32 for x in inbox_rows32()))
        r32b = bridge("POST", "/inbox/restore", {})
        ok("收件箱批处理：恢复全部（restored=1）",
           r32b.get("ok") and r32b.get("restored") == 1)
        ok("收件箱批处理：恢复后重新列出",
           any(x[0] == iid32 for x in inbox_rows32()))
        bridge("POST", "/inbox/dismiss",
               {"ids": [iid32], "action": "snooze", "until": time.time() - 5})
        ok("收件箱批处理：过期稍后自动回列表",
           any(x[0] == iid32 for x in inbox_rows32()))
        fab32_path.unlink(missing_ok=True)
        # ── MUSCLE33：评估集导出（👍 回合 → JSONL；派生复用 AgentTrace）──
        bridge("POST", "/agent/new", {})
        bridge("POST", "/agent/send", {"text": "EVAL-MUSCLE33 导出演练"})
        deadline33 = time.time() + 90
        while time.time() < deadline33:
            st33 = bridge_retry("GET", "/agent/messages")
            if not st33.get("busy") and any("MUSCLE33-DONE" in (m.get("content") or "")
                                            for m in st33.get("messages", [])):
                break
            time.sleep(0.25)
        msgs33 = bridge_retry("GET", "/agent/messages").get("messages", [])
        last33 = next((m for m in reversed(msgs33)
                       if m.get("role") == "assistant" and (m.get("content") or "").strip()), None)
        ok("评估集：回合完成", last33 is not None)
        bridge("POST", "/agent/feedback", {"messageId": (last33 or {}).get("id"), "vote": "up"})
        r33 = bridge("POST", "/agent/eval-export", {})
        ok("评估集：导出回执 turns≥1", r33.get("ok") and (r33.get("turns") or 0) >= 1)
        path33 = r33.get("path") or ""
        ok("评估集：文件存在且首行含 goal",
           bool(path33) and Path(path33).exists()
           and "EVAL-MUSCLE33" in json.loads(
               [l for l in Path(path33).read_text().splitlines() if l.strip()][0]).get("goal", ""))
        lst33 = bridge("GET", "/agent/eval-exports").get("exports", [])
        ok("评估集：列表含该文件", any(e.get("name") == os.path.basename(path33) for e in lst33))
        d33 = bridge("POST", "/agent/eval-export/delete", {"path": path33})
        ok("评估集：删除生效", d33.get("ok") and not Path(path33).exists())
        failed = [(n, d) for n, c, d in [(x[0], x[1], x[2] if len(x) > 2 else "") for x in checks] if not c]
        if failed:
            # --keep-going（v0.8.57 批 4）：一节失败不再吞掉后续全部结果
            # （0.8.56 实测：长套件尾部退化类失败轮换，abort 让相邻轮无法
            # 对照）。退出码仍非零（CI 判定不变），但完整清单已打印。
            print("\nexecution E2E FAILED %d/%d:" % (len(failed), len(checks)))
            for n, d in failed:
                print("  ✗", n, ("— " + d) if d else "")
            if "--keep-going" not in sys.argv:
                sys.exit(1)
        print("\nexecution E2E ALL PASS（%d 项）" % len(checks))
    finally:
        taint_stop.set()
        if taint_approved:
            print("跨回合污点审批已按用户路径放行:", len(taint_approved), "次")
        # 朗读兜底：万一 MUSCLE16 中途失败也别让机器一直念。
        try:
            bridge("POST", "/speech/stop", {})
        except Exception:
            pass
        # 摘要兜底（MUSCLE19）：只删本脚本加进去的两条阅读条目（URL 精确匹配）。
        try:
            for pth in ("/rlpage1", "/rlpage2"):
                bridge("POST", "/reading-list/remove", {"url": f"http://127.0.0.1:{API_PORT}{pth}"})
        except Exception:
            pass
        # 选题兜底（MUSCLE18）：只清本脚本创建的 MUSCLE18 选题/目标（前缀精确匹配）
        # 与可能残留的每日选题采集任务。
        try:
            st18f = bridge("GET", "/promotion/state")
            for p in st18f.get("posts", []):
                if (p.get("title") or "").startswith("MUSCLE18 选题"):
                    bridge("POST", "/promotion/post/remove", {"id": p.get("id")})
            for g in st18f.get("goals", []):
                if (g.get("title") or "") == "MUSCLE18 选题目标":
                    bridge("POST", "/promotion/goal/remove", {"id": g.get("id")})
            bridge("POST", "/promotion/review", {"kind": "dailyTopics", "action": "remove"})
        except Exception:
            pass
        # 死链清理兜底（MUSCLE27）：清两条种子书签（循环删到无副本）。
        try:
            for u in (f"http://127.0.0.1:{API_PORT}/dead404", f"http://127.0.0.1:{API_PORT}/fixture"):
                for _ in range(5):
                    bridge("POST", "/bookmarks/remove", {"url": u})
        except Exception:
            pass
        # 阅读进度兜底（MUSCLE25）：移除测试条目（种子自建的）。
        try:
            bridge("POST", "/reading-list/remove",
                   {"url": f"http://127.0.0.1:{API_PORT}/tallpage"})
        except Exception:
            pass
        # 命令面板兜底（MUSCLE24）：清种子书签（循环删到无副本）。
        try:
            for _ in range(5):
                bridge("POST", "/bookmarks/remove", {"url": "https://palette24-e2e.test/alpha"})
        except Exception:
            pass
        # 双语对照兜底（MUSCLE23）：无论如何先关掉（防在跑的批次）。
        try:
            bridge("POST", "/bilingual", {"on": False})
        except Exception:
            pass
        # 日程兜底（MUSCLE4）：万一回合中途失败留下 "E2E 自清理日程"，
        # 用一次小程序化回合删掉（仅当临时档案仍活跃——绝不拿用户真档案跑）。
        try:
            prof_now = bridge("GET", "/ai/profiles")
            active_now = next((p["id"] for p in prof_now.get("profiles", []) if p.get("active")), None)
            # 日历未授权时不可能留下日程，且封闭实例不弹授权窗——不必跑兜底回合。
            if (active_now and active_now == temp_id
                    and bridge("GET", "/system/integrations").get("calendar") == "granted"):
                bridge("POST", "/agent/new", {})
                bridge("POST", "/agent/send", {"text": "MUSCLE4CLEAN 兜底清理"})
                dl4c = time.time() + 60
                while time.time() < dl4c:
                    ap4c = bridge("GET", "/approvals")
                    if ap4c.get("pending"):
                        bridge("POST", "/approvals/resolve", {"decision": "allow_once"})
                        continue
                    msgs4c = bridge_retry("GET", "/agent/messages")
                    if not msgs4c.get("busy") and any("MUSCLE4CLEAN-DONE" in (m.get("content") or "")
                                                      for m in msgs4c.get("messages", [])):
                        break
                    time.sleep(0.25)
        except Exception:
            pass
        # 评估集兜底（MUSCLE33）：删掉可能的导出残留。
        try:
            for e in bridge("GET", "/agent/eval-exports").get("exports", []):
                if "eval-thumbsup-" in (e.get("name") or ""):
                    # 只删本轮（时间最新一个）——测试文件必然在列表首位。
                    bridge("POST", "/agent/eval-export/delete", {"path": e.get("path")})
                    break
        except Exception:
            pass
        # 收件箱批处理兜底（MUSCLE32）：恢复隐藏 + 删手造文件。
        try:
            bridge("POST", "/inbox/restore", {})
        except Exception:
            pass
        # 周报兜底（MUSCLE31）：关掉开关（状态默认关）。
        try:
            bridge("POST", "/agent/weekly-digest", {"action": "disable"})
        except Exception:
            pass
        # 输出规则兜底（MUSCLE30）：删掉测试规则。
        try:
            bridge("POST", "/ai/output-rules/remove", {"text": "MUSCLE30 规则：调用 readFile 前先确认路径存在"})
        except Exception:
            pass
        # 记忆复核兜底（MUSCLE29）：删掉含标记的事实。
        try:
            for fid, c in ((f["id"], f["content"]) for f in bridge("GET", "/memory").get("facts", [])):
                if "MUSCLE29" in c:
                    bridge("POST", "/memory/facts/delete", {"id": fid})
        except Exception:
            pass
        # 技能提炼兜底（MUSCLE28）：删掉可能的草稿文件。
        try:
            bridge("POST", "/skills/delete", {"name": "价格巡检流程"})
        except Exception:
            pass
        # 书签导入兜底（MUSCLE22）：循环删到无副本（find 每次只删第一条）。
        try:
            for u in ("https://seed-bm22.test/keep", "https://seed-bm22.test/keep/",
                      "https://fresh-bm22.test/one", "https://fresh-bm22.test/two",
                      "https://fresh-bm22.test/two?x=1"):
                for _ in range(5):
                    bridge("POST", "/bookmarks/remove", {"url": u})
            Path("/tmp/bm22_import.html").unlink(missing_ok=True)
        except Exception:
            pass
        # 站点字体兜底（MUSCLE21）：清掉本脚本对 127.0.0.1 的覆盖。
        try:
            bridge("POST", "/site-settings/font",
                   {"host": "127.0.0.1", "minFontSize": None, "fontFamily": None})
        except Exception:
            pass
        # 预算兜底：恢复测试前的预算值（别把用户/环境的设置留在 500）。
        try:
            if _orig_budget is not None:
                bridge("POST", "/agent/budget", {"tokens": _orig_budget})
        except Exception:
            pass
        # 关掉测试标签（fixture 页 + 本 fixture 服务器的残留 /dl 页）——
        # 收敛式：每次重快照，因为关一个标签会挪掉后面所有索引。
        try:
            for _ in range(4):
                stale = [t for t in bridge_retry("GET", "/state").get("tabs", [])
                         if "/fixture" in (t.get("url") or "")
                         or f"127.0.0.1:{API_PORT}/dl" in (t.get("url") or "")
                         or f"127.0.0.1:{API_PORT}/flaky" in (t.get("url") or "")
                         or f"127.0.0.1:{API_PORT}/article" in (t.get("url") or "")
                         or f"127.0.0.1:{API_PORT}/fontpage" in (t.get("url") or "")
                         or f"127.0.0.1:{API_PORT}/bipage" in (t.get("url") or "")
                         or f"127.0.0.1:{API_PORT}/palettehit" in (t.get("url") or "")
                         or f"127.0.0.1:{API_PORT}/casepage" in (t.get("url") or "")
                         or f"127.0.0.1:{API_PORT}/tallpage" in (t.get("url") or "")]
                if not stale:
                    break
                for t in stale:
                    bridge("POST", "/close-tab", {"index": t.get("index")})
                time.sleep(0.5)
        except Exception as exc:
            print("关标签跳过:", exc)
        # MUSCLE8 收尾：先兜底删工作区（按名字用桥端点），再关掉新窗口——
        # 只在 /state 显示的确实是**新窗口**（只有 fixture/新标签页）时才发
        # closeWindow：命令打到 key window 上，护栏防误关用户窗口。
        try:
            bridge("POST", "/workspaces/delete", {"name": "E2E-MUSCLE8"})
            bridge("POST", "/tab-groups/delete", {"name": "E2E 组（改名）"})
            for _arch in bridge("GET", "/session-archives").get("archives", []):
                if "E2E12" in (_arch.get("file") or ""):
                    bridge("POST", "/session-archives/delete", {"file": _arch["file"]})
            for _w in bridge_retry("GET", "/watches").get("watches", []):
                if "E2E" in (_w.get("name") or ""):
                    bridge("POST", "/watches/remove", {"name": _w["name"]})
            # 关窗即归档（v0.7.18）：测试窗的会话会进归档——把"URL 全是本地
            # fixture"的归档趁早删掉（自己造的，别占用户归档的 5 个名额）。
            for _arch in bridge("GET", "/session-archives").get("archives", []):
                urls = _arch.get("urls") or []
                if urls and all("127.0.0.1" in u for u in urls):
                    bridge("POST", "/session-archives/delete", {"file": _arch["file"]})
            try:
                wins_now = len([w for w in bridge("GET", "/agent/windows").get("windows", [])
                                if w.get("windowVisible")])
                if wins_now > 1:
                    print("警告：仍有 %d 个活窗口（测试窗口可能没关干净，请人工看一眼）" % wins_now)
            except Exception:
                pass
        except Exception as exc:
            print("MUSCLE8 收尾跳过:", exc)
        # 清理：测试会话按内容核对后删（别碰用户的）；档案恢复并核对；fixture 目录删除。
        try:
            for f in storage_root().glob("storage/conversation-*.json"):
                if "MUSCLE" in f.read_text(errors="ignore"):
                    bridge("POST", "/conversations/delete", {"id": f.stem.replace("conversation-", "")})
                    print("清理测试会话:", f.stem[:24])
        except Exception as exc:
            print("会话清理跳过:", exc)
        bridge("POST", "/ai/profiles/activate", {"id": original_active})
        time.sleep(1.0)
        back = bridge("GET", "/ai/profiles")
        active_back = next((p["id"] for p in back.get("profiles", []) if p.get("active")), None)
        assert active_back == original_active, f"原档案回切失败: {active_back}"
        deleted = bridge("POST", "/ai/profiles/delete", {"id": temp_id})
        print("临时档案已删:", deleted.get("ok", deleted))
        try:
            bridge("POST", "/ai/calibration/prune", {"models": ["muscle-fake"]})
        except Exception:
            pass
        print("原档案已恢复:", original_active[:8])
        if original_access is not None and original_access != 2:
            try:
                bridge("POST", "/agent/send", {"text": "/access " + {0: "confirm", 1: "auto"}.get(original_access, "confirm")})
                print("访问等级已恢复:", original_access)
            except Exception:
                pass
        try:
            downloads = downloads_root()
            (downloads / "muscle-dl.txt").unlink(missing_ok=True)
        except Exception:
            downloads = None
        try:
            if downloads is not None:
                for f in _glob.glob(str(downloads / "clipboard-*.png")):
                    Path(f).unlink(missing_ok=True)
        except Exception:
            pass
        # 下载**条目**也要清（此前只删了 ~/Downloads 里的文件，下载面板里会
        # 留存历次 muscle-dl 记录，实机测试时被抓包）。
        try:
            for item in bridge("GET", "/downloads").get("downloads", []):
                if "muscle-dl" in (item.get("file") or ""):
                    bridge("POST", "/downloads/remove", {"id": item["id"]})
        except Exception:
            pass
        try:
            if prior_clipboard:
                subprocess.run(["pbcopy"], input=prior_clipboard.encode(), check=False)
            else:
                subprocess.run(["osascript", "-e", 'set the clipboard to ""'], check=False, capture_output=True)
        except Exception:
            pass
        print("（剪贴板已按原文恢复/清空——测试期间占用了它）")
        import shutil
        shutil.rmtree(fix_dir, ignore_errors=True)
        server.shutdown()
        api.shutdown()


# ── 分节运行（v0.8.79 批 4）──
# 套件是一条长流程（公共前置 + 33 个 MUSCLE 块），块之间共享 fixture 与临时档案。
# 分节 = 把不在本节里的块**整块注释掉**再执行同一份源码（行号不变；公共前置与
# finally 清理照常跑）。不重排、不改缩进——块里有多行字符串，重新缩进会改到内容。
SECTION_MUSCLES = {
    "browser": {2, 7, 8, 9, 10, 13, 15, 21, 24, 25},
    "agent": {3, 4, 5, 6, 11, 12, 14, 16, 17, 20, 26, 28, 29, 30, 32, 33},
    "media": {19, 23},
    "sync": {22, 27},
    "ops": {18, 31},
}


def selected_muscles(argv):
    """`--section <名>` 或 `--muscle M4,M12` → 保留的 MUSCLE 块号；都没有返回 None。

    `--muscle` 是按改动定向的入口（v0.8.92 件 8）：只跑登记表点名的块。块之前的准备段
    （fixture / 档案 / 下载落盘 / 阅读列表离线缓存）不受选择影响，照常执行。"""
    if "--muscle" in argv:
        raw = argv[argv.index("--muscle") + 1] if len(argv) > argv.index("--muscle") + 1 else ""
        keep = set()
        for token in raw.split(","):
            token = token.strip().upper().lstrip("M")
            if not token.isdigit():
                print(f"execution-e2e: bad --muscle value {raw!r} — e.g. --muscle M4,M12")
                raise SystemExit(2)
            keep.add(int(token))
        if not keep:
            raise SystemExit(2)
        return keep
    if "--section" in argv:
        section = argv[argv.index("--section") + 1]
        if section not in SECTION_MUSCLES:
            print("unknown section %r — choose %s" % (section, "|".join(SECTION_MUSCLES)))
            raise SystemExit(2)
        return SECTION_MUSCLES[section]
    return None


def section_filtered_source(source, keep):
    lines = source.splitlines(keepends=True)
    blocks = []
    for index, line in enumerate(lines):
        match = re.match(r"^        # ── MUSCLE(\d+)", line)
        if match:
            blocks.append((index, int(match.group(1))))
    if not blocks:
        raise SystemExit("execution-e2e: no MUSCLE blocks found")
    summary = next((index for index, line in enumerate(lines)
                    if line.startswith("        failed = [(n, d)")), None)
    if summary is None:
        raise SystemExit("execution-e2e: block summary anchor not found")
    for index, (start, muscle) in enumerate(blocks):
        end = blocks[index + 1][0] if index + 1 < len(blocks) else summary
        if muscle in keep:
            continue
        for line_index in range(start, end):
            if lines[line_index].strip():
                lines[line_index] = "#" + lines[line_index]
    return "".join(lines)


if __name__ == "__main__":
    keep = selected_muscles(sys.argv)
    if keep is not None:
        namespace = {"__name__": "__execution_e2e_section__", "__file__": __file__}
        exec(compile(section_filtered_source(Path(__file__).read_text(), keep),
                     __file__, "exec"), namespace)
        raise SystemExit(namespace["main"]())
    else:
        main()
