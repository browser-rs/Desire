#!/usr/bin/env python3
"""截图与捕获 E2E（v0.8.91 批 2）：自包含，运行前只需应用以 --automation 启动。

本地门控（不进 CI）：**需要前台激活**（整页截图走 WKWebView）与**屏幕录制权限**
（窗口捕获 / GIF / 贴图）。用户正在用机器时不要跑——会抢焦点。

覆盖（按节）：
  fullpage  整页截图 PNG 长图：短页 2× 单张、超限降 1×、再超限均分多段、
            段序自上而下（色带顺序）、像素尺寸、truncated 判定、错误回执、
            旧 PDF 行为不变；
  window    窗口捕获：选窗命中与产物尺寸；
  pins      贴图：建/列/缩放/OCR/关闭、窗口数、不夺 key window；
  ball      悬浮球能力盘（件 11）：目录条数 = allCases、排序表补齐新能力、全量盘可开；
            「贴图」读剪贴板（系统剪贴板先备份、测完还原）、「整页截图」落截图目录并在
            当前标签打开、「讲解视频」投递给 Agent。「录 GIF」不在内（选目标层没有桥侧
            取消入口，未授权时还会弹系统授权窗）——归目测；
  gif       GIF 录制：帧数/循环/取消无残件；
  audio      出声标签中心：两个标签同时出声 → 菜单 2 条；逐个/全部暂停；播放/暂停键
            暂停最近出声标签、再按恢复；全部静音；没有可暂停/恢复的不拦按键。
  contextmenu 右键菜单：哪些目标拦/哪些放行（输入框、可编辑区、canvas 保持原生）、
            图片/链接/选区/空白处各出哪些条目（经干跑开关，不弹模态菜单）。

fixture 页面由脚本自带的 HTTP 服务提供（临时端口，退出即释放）。
用法：python3 tests/capture-e2e.py [all|fullpage|window|pins|gif|contextmenu|audio|ball]
"""
import glob
import json
import os
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse
import urllib.request
import zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from e2e_guard import guard_single_dev_instance
from e2e_lib.activation import activate_dev_instance, ensure_active

SECTION = sys.argv[1] if len(sys.argv) > 1 else "all"
BASE = os.environ.get("DESIRE_BASE", "http://127.0.0.1:8799")
TMP = "/tmp/desire-capture-e2e"
FFMPEG = next((p for p in ("/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/usr/bin/ffmpeg")
               if os.path.exists(p)), "ffmpeg")
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PBKIT = os.path.join(TMP, "pbkit")
# 色带顺序与 fixture 一致：红、绿、蓝、黄循环，每带 1000 CSS px。
BAND_COLORS = [(255, 0, 0), (0, 128, 0), (0, 0, 255), (255, 255, 0)]
BAND_HEIGHT = 1000
res = []
created_tabs = []
# 本次运行自己产出的文件（按记录的路径删，别按通配扫）。
produced_files = []
server = None


def call(path, payload=None, timeout=180):
    data = json.dumps(payload).encode() if payload is not None else None
    req = urllib.request.Request(BASE + path, data=data,
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as response:
        return json.load(response)


def check(name, ok, detail=""):
    res.append((name, bool(ok)))
    mark = "✓" if ok else "✗"
    print(f"{mark} {name}" + (f" — {detail}" if detail and not ok else ""))


# ---------- fixture 服务 ----------

class FixtureHandler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        if parsed.path == "/bands":
            query = urllib.parse.parse_qs(parsed.query)
            count = min(200, max(1, int(query.get("n", ["3"])[0])))
            bands = "".join(
                f'<div class="band" style="background:rgb{BAND_COLORS[i % 4]}">band {i}</div>'
                for i in range(count))
            body = ("<!doctype html><html><head><meta charset='utf-8'><style>"
                    "html,body{margin:0;padding:0}"
                    ".band{height:%dpx;width:100%%;display:flex;align-items:center;"
                    "justify-content:center;font:48px sans-serif;color:#fff}"
                    "</style></head><body>%s</body></html>" % (BAND_HEIGHT, bands)).encode()
        elif parsed.path in ("/grow", "/fixed"):
            if parsed.path == "/fixed":
                # 带 fixed 悬浮块的 30 带长页：分片时首片保留、后续片不得重复。
                count = min(200, max(1, int(urllib.parse.parse_qs(parsed.query).get("n", ["30"])[0])))
                bands = "".join(
                    f'<div class="band" style="background:rgb{BAND_COLORS[i % 4]}">band {i}</div>'
                    for i in range(count))
                body = ("<!doctype html><html><head><meta charset='utf-8'><style>"
                        "html,body{margin:0;padding:0}"
                        ".band{height:%dpx;width:100%%}</style></head><body>"
                        "<div id='fixedbox' style='position:fixed;top:0;left:0;width:200px;"
                        "height:200px;background:#000;z-index:9'></div>%s</body></html>"
                        % (BAND_HEIGHT, bands)).encode()
            else:
                body = ("<!doctype html><html><head><meta charset='utf-8'><style>"
                        "html,body{margin:0;padding:0}"
                        ".band{height:%dpx;width:100%%}</style></head><body>"
                        "<script>var i=0;var t=setInterval(function(){"
                        "var d=document.createElement('div');d.className='band';"
                        "d.style.background='rgb'+(%r)[i%%4];document.body.appendChild(d);"
                        "if(++i>=80)clearInterval(t);},60);</script></body></html>"
                        % (BAND_HEIGHT, BAND_COLORS)).encode()
        elif parsed.path == "/tone":
            # 出声标签中心的目标：自动播放的近无声音频（幅度 ±1 LSB，人耳听不见）。
            tag = urllib.parse.parse_qs(parsed.query).get("n", ["x"])[0]
            tag = "".join(ch for ch in tag if ch.isalnum())[:12] or "x"
            body = ("<!doctype html><html><head><meta charset='utf-8'>"
                    f"<title>tone-{tag}</title></head><body>"
                    "<audio id='a' autoplay loop src='/tone.wav'></audio></body></html>").encode()
        elif parsed.path == "/tone.wav":
            rate, seconds = 22050, 2
            samples = b"".join(struct.pack("<h", 1 if (i // 110) % 2 == 0 else -1)
                               for i in range(rate * seconds))
            body = (b"RIFF" + struct.pack("<I", 36 + len(samples)) + b"WAVEfmt "
                    + struct.pack("<IHHIIHH", 16, 1, 1, rate, rate * 2, 2, 16)
                    + b"data" + struct.pack("<I", len(samples)) + samples)
        elif parsed.path == "/menu":
            # 右键菜单的目标：普通段落 / 输入框 / 可编辑区 / canvas / 链接 / 图片。
            body = ("<!doctype html><html><head><meta charset='utf-8'><title>capture-menu</title></head>"
                    "<body style='margin:20px;font:16px sans-serif'>"
                    "<p id='plain'>plain paragraph for the page menu</p>"
                    "<input id='field' value='typed text'>"
                    "<div id='ce' contenteditable='true'>editable div</div>"
                    "<canvas id='cv' width='80' height='40'></canvas>"
                    "<p><a id='lnk' href='/menu-target'>a link</a></p>"
                    "<img id='pic' src='/pic.png' width='40' height='40' alt=''>"
                    "</body></html>").encode()
        elif parsed.path == "/pic.png":
            body = ("<!doctype html><title>pic</title>").encode()
        elif parsed.path == "/animate":
            # GIF 录制的目标：四色块按 100ms 步进轮换——画面持续变化，保证持续出帧。
            body = ("<!doctype html><html><head><meta charset='utf-8'><title>capture-gif-target</title>"
                    "<style>html,body{margin:0;height:100%;overflow:hidden;background:#111}"
                    ".cell{position:absolute;width:50%;height:50%;animation:cycle 0.4s steps(1,end) infinite}"
                    "@keyframes cycle{0%{background:#ff3b30}25%{background:#34c759}"
                    "50%{background:#0a84ff}75%{background:#ffcc00}100%{background:#ff3b30}}"
                    "#a{left:0;top:0}#b{left:50%;top:0;animation-delay:-0.1s}"
                    "#c{left:0;top:50%;animation-delay:-0.2s}#d{left:50%;top:50%;animation-delay:-0.3s}"
                    "</style></head><body><div class='cell' id='a'></div><div class='cell' id='b'></div>"
                    "<div class='cell' id='c'></div><div class='cell' id='d'></div></body></html>").encode()
        elif parsed.path == "/title":
            name = urllib.parse.parse_qs(parsed.query).get("name", ["capture fixture"])[0]
            name = "".join(ch for ch in name if ch.isalnum() or ch in "-_").strip() or "capture fixture"
            body = ("<!doctype html><html><head><meta charset='utf-8'>"
                    f"<title>{name}</title></head>"
                    "<body style='margin:0;background:#1d1d1f;color:#fff;"
                    "font:40px sans-serif;display:flex;align-items:center;justify-content:center;height:100vh'>"
                    f"{name}</body></html>").encode()
        else:
            body = b"<!doctype html><title>capture fixture</title><p>ok</p>"
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def start_fixture():
    global server
    server = ThreadingHTTPServer(("127.0.0.1", 0), FixtureHandler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return f"http://127.0.0.1:{server.server_address[1]}"


# ---------- 工具 ----------

def activate():
    # 按路径激活桥所在实例（用户开着安装版时，按名字激活会打到安装版身上）。
    activate_dev_instance()
    deadline = time.time() + 12
    while time.time() < deadline:
        try:
            ensure_active(BASE, timeout=3)
            return True
        except RuntimeError:
            time.sleep(0.4)
        except OSError:
            time.sleep(0.4)
    return False


def open_tab(url):
    out = call("/new-tab", {"url": url})
    index = out.get("index")
    if index is None:
        raise RuntimeError(f"new-tab 无 index：{out}")
    created_tabs.append(index)
    deadline = time.time() + 20
    while time.time() < deadline:
        try:
            meta = call("/page/url?" + urllib.parse.urlencode({"index": index}))
            if not meta.get("isLoading") and str(meta.get("url", "")).startswith("http"):
                time.sleep(0.3)
                return index
        except OSError:
            pass
        time.sleep(0.25)
    return index


def js(index, script):
    """/execute 回包 {"result": …}；脚本自己负责可 JSON 化的返回。"""
    return call("/execute", {"index": index, "js": script}).get("result")


def png_size(path):
    with open(path, "rb") as handle:
        header = handle.read(24)
    if header[:8] != b"\x89PNG\r\n\x1a\n":
        return None
    return struct.unpack(">II", header[16:24])


def avg_rgb(path, x, y, w, h):
    """区域平均色（ffmpeg 裁剪后缩成 1×1）；读不出返回 None。"""
    out = subprocess.run(
        [FFMPEG, "-v", "error", "-i", path, "-vf", f"crop={w}:{h}:{x}:{y},scale=1:1",
         "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
        capture_output=True).stdout
    return tuple(out[:3]) if len(out) >= 3 else None


def near(actual, expected, tolerance=12):
    return actual is not None and all(abs(a - b) <= tolerance for a, b in zip(actual, expected))


def make_png(path, width, height, rgb):
    """纯色 PNG（无第三方依赖）：贴图/取色的已知输入。"""
    def chunk(tag, data):
        return (struct.pack(">I", len(data)) + tag + data
                + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff))
    row = b"\x00" + bytes(rgb) * width
    with open(path, "wb") as handle:
        handle.write(b"\x89PNG\r\n\x1a\n"
                     + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
                     + chunk(b"IDAT", zlib.compress(row * height))
                     + chunk(b"IEND", b""))


def parse_gif(path):
    """最小 GIF 解析：尺寸 / 帧数 / 逐帧延时（厘秒）/ NETSCAPE 循环次数。头不对返回 None。"""
    with open(path, "rb") as handle:
        data = handle.read()
    if data[:6] not in (b"GIF87a", b"GIF89a"):
        return None
    width, height = struct.unpack("<HH", data[6:10])
    flags = data[10]
    pos = 13
    if flags & 0x80:
        pos += 3 * (2 << (flags & 7))
    frames, delays, loop, pending_delay = 0, [], None, 0
    while pos < len(data):
        marker = data[pos]
        if marker == 0x3B:
            break
        if marker == 0x21:
            label = data[pos + 1]
            pos += 2
            if label == 0xF9 and data[pos] >= 4:
                pending_delay = struct.unpack("<H", data[pos + 2:pos + 4])[0]
            if label == 0xFF:
                size = data[pos]
                app = data[pos + 1:pos + 1 + size]
                pos += 1 + size
                sub = b""
                while pos < len(data) and data[pos] != 0:
                    size = data[pos]
                    sub += data[pos + 1:pos + 1 + size]
                    pos += 1 + size
                pos += 1
                if app == b"NETSCAPE2.0" and len(sub) >= 3:
                    loop = struct.unpack("<H", sub[1:3])[0]
            else:
                while pos < len(data) and data[pos] != 0:
                    pos += 1 + data[pos]
                pos += 1
        elif marker == 0x2C:
            local_flags = data[pos + 9]
            pos += 10
            if local_flags & 0x80:
                pos += 3 * (2 << (local_flags & 7))
            pos += 1
            while pos < len(data) and data[pos] != 0:
                pos += 1 + data[pos]
            pos += 1
            frames += 1
            delays.append(pending_delay)
            pending_delay = 0
        else:
            break
    return {"width": width, "height": height, "frames": frames, "delays": delays, "loop": loop}


def gif_residue(directory):
    """编码中断留下的半成品 + 帧序列临时目录。"""
    partial = [name for name in os.listdir(directory) if name.endswith(".partial.gif")] if os.path.isdir(directory) else []
    temp_root = tempfile.gettempdir()
    temp = [name for name in os.listdir(temp_root) if name.startswith("desire-gif-")]
    return partial, temp


def close_tabs():
    for index in sorted(created_tabs, reverse=True):
        try:
            call("/close-tab", {"index": index}, timeout=20)
        except OSError:
            pass
    created_tabs.clear()


# ---------- 节：整页截图 ----------

def capture_fullpage(index, base, scale=2):
    return call("/screenshot/fullpage",
                {"index": index, "format": "png", "dir": TMP, "base": base, "scale": scale},
                timeout=180)


def test_fullpage(origin):
    print("\n== 整页截图 PNG ==")
    os.makedirs(TMP, exist_ok=True)
    # 短页：2× 单张
    index = open_tab(f"{origin}/bands?n=3")
    try:
        dims = json.loads(js(index, "JSON.stringify({w:document.documentElement.scrollWidth,"
                                    "h:document.documentElement.scrollHeight})"))
        doc_w, doc_h = int(dims["w"]), int(dims["h"])
    except Exception:
        doc_w, doc_h = 0, 0
    check("整页：文档尺寸可读（3 带 = 3000px）", doc_h == 3 * BAND_HEIGHT, f"{doc_w}x{doc_h} w={doc_w}")
    out = capture_fullpage(index, "short")
    files = out.get("files") or []
    check("整页：短页出 1 个文件", out.get("count") == 1 and len(files) == 1, out)
    if files:
        size = png_size(files[0]["path"])
        check("整页：回执尺寸 = 文件 IHDR", size == (files[0]["width"], files[0]["height"]), (size, files[0]))
        check("整页：2× 不降档", out.get("scale") == 2 and out.get("downgraded") is False
              and out.get("split") is False and out.get("truncated") is False, out)
        if size and doc_h:
            check("整页：像素高 = 文档高 × 2（±4）", abs(size[1] - doc_h * 2) <= 4, (size, doc_h))
            check("整页：像素宽 = 文档宽 × 2（±4）", abs(size[0] - doc_w * 2) <= 4, (size, doc_w))
            # 段序自上而下：第 0 带在顶部、第 2 带在底部（取向错了就互换）
            check("整页：顶部 = 第 0 带（红）", near(avg_rgb(files[0]["path"], 4, 2 * 500, 24, 40), BAND_COLORS[0]),
                  avg_rgb(files[0]["path"], 4, 2 * 500, 24, 40))
            check("整页：底部 = 第 2 带（蓝）", near(avg_rgb(files[0]["path"], 4, 2 * 2500, 24, 40), BAND_COLORS[2]),
                  avg_rgb(files[0]["path"], 4, 2 * 2500, 24, 40))
    # 超限：降 1× 单张
    index = open_tab(f"{origin}/bands?n=15")
    out = capture_fullpage(index, "tall")
    files = out.get("files") or []
    check("整页：15000px 降到 1× 仍 1 张", out.get("scale") == 1 and out.get("downgraded") is True
          and out.get("split") is False and len(files) == 1, out)
    if files:
        size = png_size(files[0]["path"])
        check("整页：1× 像素高 ≈ 15000", size is not None and abs(size[1] - 15000) <= 4, size)
        check("整页：1× 顶部仍是第 0 带（红）", near(avg_rgb(files[0]["path"], 4, 500, 24, 40), BAND_COLORS[0]))
        # 14400pt 之外的内容（PDF 规格上限）必须截到——分片生效的证据
        check("整页：超出 PDF 单页上限的底部内容（带 14，蓝）截到了",
              near(avg_rgb(files[0]["path"], 4, 14900, 24, 40), BAND_COLORS[14 % 4]),
              avg_rgb(files[0]["path"], 4, 14900, 24, 40))
    # 再超限：均分两段
    index = open_tab(f"{origin}/bands?n=30")
    out = capture_fullpage(index, "split")
    files = out.get("files") or []
    check("整页：30000px 切 2 段（1×）", out.get("split") is True and out.get("scale") == 1
          and len(files) == 2, out)
    if len(files) == 2:
        top, bottom = files[0]["path"], files[1]["path"]
        s0, s1 = png_size(top), png_size(bottom)
        check("整页：两段各 15000 高", s0 and s1 and abs(s0[1] - 15000) <= 4 and abs(s1[1] - 15000) <= 4, (s0, s1))
        check("整页：文件名带 -01/-02", top.endswith("-01.png") and bottom.endswith("-02.png"), (top, bottom))
        # 段序：第 1 段顶=带 0（红）、底=带 14（蓝）；第 2 段顶=带 15（黄）、底=带 29（黄）
        samples = [
            ("第 1 段顶部 = 带 0（红）", avg_rgb(top, 4, 500, 24, 40), BAND_COLORS[0]),
            ("第 1 段底部 = 带 14（蓝）", avg_rgb(top, 4, 14500, 24, 40), BAND_COLORS[14 % 4]),
            ("第 2 段顶部 = 带 15（黄）", avg_rgb(bottom, 4, 500, 24, 40), BAND_COLORS[15 % 4]),
            ("第 2 段底部 = 带 29（黄）", avg_rgb(bottom, 4, 14500, 24, 40), BAND_COLORS[29 % 4]),
        ]
        for name, actual, expected in samples:
            check(f"整页：{name}", near(actual, expected), actual)
    # 带 fixed 悬浮块的长页：首片保留一次，后续片/第二段不得重复；截完页面状态还原
    index = open_tab(f"{origin}/fixed?n=30")
    out = capture_fullpage(index, "fixed")
    files = out.get("files") or []
    check("整页：带 fixed 元素的页面也切 2 段", len(files) == 2 and out.get("split") is True, out)
    if len(files) == 2:
        top, bottom = files[0]["path"], files[1]["path"]
        check("整页：fixed 块在页首保留一次（黑）", near(avg_rgb(top, 4, 100, 24, 40), (0, 0, 0)),
              avg_rgb(top, 4, 100, 24, 40))
        check("整页：第二片顶部不重复 fixed 块（带 14，蓝）",
              near(avg_rgb(top, 4, 14100, 24, 40), BAND_COLORS[14 % 4]), avg_rgb(top, 4, 14100, 24, 40))
        check("整页：第二段顶部不重复 fixed 块（带 15，黄）",
              near(avg_rgb(bottom, 4, 100, 24, 40), BAND_COLORS[15 % 4]), avg_rgb(bottom, 4, 100, 24, 40))
    state = json.loads(js(index, "JSON.stringify({m:getComputedStyle(document.documentElement).marginTop,"
                                  "v:getComputedStyle(document.getElementById('fixedbox')).visibility,"
                                  "s:window.__desireFullPageMargin===null&&window.__desireFullPageHidden===null})"))
    check("整页：截完还原页面状态（边距/固定元素可见/临时量清空）",
          state.get("m") == "0px" and state.get("v") == "visible" and state.get("s") is True, state)
    # 持续长高的页面 → truncated
    index = open_tab(f"{origin}/grow")
    out = capture_fullpage(index, "grow")
    check("整页：边截边长的页面标 truncated", out.get("truncated") is True, out)
    # 错误回执
    blank = call("/new-tab", {})
    blank_index = blank.get("index")
    if blank_index is not None:
        created_tabs.append(blank_index)
    bad = call("/screenshot/fullpage", {"index": blank_index, "format": "png", "dir": TMP, "base": "blank"})
    check("整页：新标签页回执 error", isinstance(bad.get("error"), str) and bad.get("error"), bad)
    # 旧 PDF 行为不变
    index = open_tab(f"{origin}/bands?n=2")
    pdf = call("/screenshot/fullpage", {"index": index})
    path = pdf.get("path", "")
    head = b""
    if path and os.path.exists(path):
        with open(path, "rb") as handle:
            head = handle.read(5)
    check("整页：不带 format 仍是 PDF（旧行为）", head == b"%PDF-", pdf)


# ---------- 节：窗口捕获 ----------

def require_permission(label):
    """屏幕录制权限是窗口/GIF/贴图（系统截屏部分）的环境前置。"""
    status = call("/capture/status")
    if status.get("screenRecording"):
        return True
    check(f"{label}：屏幕录制权限已授予（环境前置，未授权则本节无法验证）", False,
          "未授权——系统设置 → 隐私与安全性 → 屏幕录制 → 勾选开发构建的 Desire，然后重启实例补跑")
    return False


def test_window(origin):
    print("\n== 窗口捕获 ==")
    if not require_permission("窗口"):
        return
    title = "capture-window-target"
    open_tab(f"{origin}/title?name={title}")
    listing = call("/capture/windows")
    windows = listing.get("windows", [])
    target = next((w for w in windows if title in (w.get("title") or "")), None)
    check("窗口：列得到目标窗口（标题 = 标签页标题）", target is not None,
          [(w.get("title") or "")[:30] for w in windows][:8])
    if target:
        frame = target["frame"]
        pick = call("/capture/pick", {"x": frame["x"] + frame["w"] / 2, "y": frame["y"] + frame["h"] / 2})
        check("窗口：窗口中心点拾取到本应用的窗口",
              (pick.get("window") or {}).get("bundle") == target.get("bundle"), pick)
        out = call("/screenshot/window", {"title": title, "dir": TMP, "base": "window-target"})
        scale = out.get("scale") or 0
        check("窗口：产物尺寸 = 窗口 frame × 屏幕倍率",
              scale > 0 and out.get("width") == round(frame["w"] * scale)
              and out.get("height") == round(frame["h"] * scale),
              {"out": {k: out.get(k) for k in ("width", "height", "scale")}, "frame": frame})
        size = png_size(out["path"]) if out.get("path") else None
        check("窗口：文件 IHDR 与回执一致", size == (out.get("width"), out.get("height")), (size,))
    bad = call("/screenshot/window", {"title": "no-such-window-title-xyz", "dir": TMP})
    check("窗口：无匹配窗口回执 error", isinstance(bad.get("error"), str) and bad.get("error"), bad)


# ---------- 节：贴图 ----------

def test_pins(origin):
    print("\n== 贴图 ==")
    os.makedirs(TMP, exist_ok=True)
    red = os.path.join(TMP, "pin-red.png")
    make_png(red, 100, 100, (255, 0, 0))
    center = (260, 260)   # 主屏左下原点（屏幕坐标，左下原点）——避开屏幕中央
    windows_before = len(call("/windows").get("windows") or [])
    out = call("/pins", {"action": "create", "path": red, "cx": center[0], "cy": center[1]})
    pin_id = out.get("id")
    check("贴图：从文件创建（回执 id）", isinstance(pin_id, str) and pin_id, out)
    if not pin_id:
        return
    try:
        listing = call("/pins")
        pins = listing.get("pins") or []
        check("贴图：列表 1 张、像素尺寸 = 源图", listing.get("count") == 1 and len(pins) == 1
              and pins and (pins[0].get("pixelWidth"), pins[0].get("pixelHeight")) == (100, 100), listing)
        if pins:
            frame = pins[0].get("frame") or {}
            check("贴图：frame = 像素尺寸 1:1、中心落在指定点",
                  abs(frame.get("x", 0) + frame.get("w", 0) / 2 - center[0]) <= 0.5
                  and abs(frame.get("y", 0) + frame.get("h", 0) / 2 - center[1]) <= 0.5
                  and abs(frame.get("w", 0) - 100) <= 0.5 and abs(frame.get("h", 0) - 100) <= 0.5, frame)
            check("贴图：真实 OS 窗口且在屏上（windowNumber > 0、onscreen）",
                  pins[0].get("windowNumber", 0) > 0 and pins[0].get("onscreen") is True, pins[0])
            check("贴图：非激活——贴图不当 key window", listing.get("keyWindowIsPin") is False, listing)
            windows_during = len(call("/windows").get("windows") or [])
            check("贴图：应用可见窗口数 +1", windows_during == windows_before + 1,
                  (windows_before, windows_during))
        color = call("/pins/color", {"id": pin_id, "x": center[0], "y": center[1]}).get("color")
        check("贴图：取色 = 源图纯色（FF0000）", color == "FF0000", color)
        outside = call("/pins/color", {"id": pin_id, "x": center[0], "y": center[1] + 80}).get("color")
        check("贴图：点在图外 → 无颜色", outside is None, outside)

        # 缩放：不指定锚点 = 以面板中心为锚
        ok = call("/pins", {"action": "update", "id": pin_id, "scale": 2})
        pin = (call("/pins").get("pins") or [{}])[0]
        frame = pin.get("frame") or {}
        check("贴图：缩放 2× → frame 翻倍、中心不动", ok.get("ok") is True and pin.get("scale") == 2
              and abs(frame.get("w", 0) - 200) <= 0.5 and abs(frame.get("h", 0) - 200) <= 0.5
              and abs(frame.get("x", 0) + frame.get("w", 0) / 2 - center[0]) <= 0.5, pin)
        # 指定锚点：锚点下的内容不跑
        anchor = (frame.get("x", 0) + 150, frame.get("y", 0) + 50)
        call("/pins", {"action": "update", "id": pin_id, "scale": 1, "ax": anchor[0], "ay": anchor[1]})
        pin = (call("/pins").get("pins") or [{}])[0]
        frame = pin.get("frame") or {}
        # 锚点在 200 宽 frame 内的 (150, 50)；缩回 100 后它应在 (75, 25)
        check("贴图：指定锚点缩放——锚点屏幕位置不动",
              abs(frame.get("x", 0) + 75 - anchor[0]) <= 0.5 and abs(frame.get("y", 0) + 25 - anchor[1]) <= 0.5
              and abs(frame.get("w", 0) - 100) <= 0.5, (frame, anchor))
        call("/pins", {"action": "update", "id": pin_id, "scale": 100})
        high = (call("/pins").get("pins") or [{}])[0].get("scale")
        call("/pins", {"action": "update", "id": pin_id, "scale": 0})
        low = (call("/pins").get("pins") or [{}])[0].get("scale")
        check("贴图：缩放钳制 0.1…8", high == 8 and low == 0.1, (high, low))
        call("/pins", {"action": "update", "id": pin_id, "opacity": 0.05})
        faint = (call("/pins").get("pins") or [{}])[0].get("opacity")
        call("/pins", {"action": "update", "id": pin_id, "opacity": 5})
        solid = (call("/pins").get("pins") or [{}])[0].get("opacity")
        check("贴图：不透明度钳制 0.15…1", abs((faint or 0) - 0.15) < 1e-9 and solid == 1, (faint, solid))

        call("/pins", {"action": "update", "id": pin_id, "scale": 1})
        call("/pins", {"action": "update", "id": pin_id, "rotation": 90})
        pin = (call("/pins").get("pins") or [{}])[0]
        check("贴图：旋转 90° → rotation=90", pin.get("rotation") == 90, pin.get("rotation"))
        rotated = call("/pins/color", {"id": pin_id, "x": center[0], "y": center[1]}).get("color")
        check("贴图：旋转后中心取色仍是源图色", rotated == "FF0000", rotated)

        call("/pins", {"action": "update", "id": pin_id, "collapsed": True})
        pin = (call("/pins").get("pins") or [{}])[0]
        frame = pin.get("frame") or {}
        check("贴图：收起 → 64×64", pin.get("collapsed") is True and frame.get("w") == 64 and frame.get("h") == 64, pin)
        still_on = pin.get("onscreen")
        call("/pins", {"action": "update", "id": pin_id, "collapsed": False})
        pin = (call("/pins").get("pins") or [{}])[0]
        frame = pin.get("frame") or {}
        check("贴图：展开 → 还原尺寸", pin.get("collapsed") is False and frame.get("w") == 100
              and frame.get("h") == 100 and still_on is True, pin)

        call("/pins", {"action": "update", "id": pin_id, "frame": {"x": 300, "y": 200, "w": 80, "h": 60}})
        pin = (call("/pins").get("pins") or [{}])[0]
        frame = pin.get("frame") or {}
        check("贴图：移动/改 frame 生效", (frame.get("x"), frame.get("y"), frame.get("w"), frame.get("h")) == (300, 200, 80, 60), frame)

        # OCR：网页快照 → 文件 → 贴图 → 识别出已知文字
        marker = "DESIRE-PIN-2468"
        index = open_tab(f"{origin}/title?name={marker}")
        with urllib.request.urlopen(BASE + "/screenshot?" + urllib.parse.urlencode({"index": index}), timeout=60) as r:
            shot = json.load(r)
        text_out = {}
        if shot.get("path") and os.path.exists(shot["path"]):
            created = call("/pins", {"action": "create", "path": shot["path"], "cx": center[0], "cy": center[1]})
            text_id = created.get("id")
            if text_id:
                # 立刻缩到角落：别拿整页快照挡住用户屏幕
                call("/pins", {"action": "update", "id": text_id,
                               "frame": {"x": 160, "y": 160, "w": 200, "h": 130}})
                text_out = call("/pins/ocr", {"id": text_id}, timeout=60)
                call("/pins", {"action": "close", "id": text_id})
        text = " ".join(str(text_out.get("text", "")).split())
        check("贴图：网页快照贴图 OCR 认出已知文字", "2468" in text and "PIN" in text, (shot.get("path"), text[:80]))

        out = call("/pins", {"action": "close", "id": pin_id})
        check("贴图：关闭 → 0", out.get("ok") is True and out.get("count") == 0
              and call("/pins").get("count") == 0, out)
        check("贴图：关闭后应用可见窗口数还原", len(call("/windows").get("windows") or []) == windows_before)
    finally:
        call("/pins", {"action": "closeAll"})

    not_image = os.path.join(TMP, "pin-not-image.txt")
    with open(not_image, "w") as handle:
        handle.write("not a png")
    bad = call("/pins", {"action": "create", "path": not_image})
    check("贴图：非图片文件 → error", isinstance(bad.get("error"), str) and bad.get("error"), bad)
    missing = call("/pins", {"action": "create", "path": os.path.join(TMP, "no-such-file.png")})
    check("贴图：文件不存在 → error", isinstance(missing.get("error"), str) and missing.get("error"), missing)
    unknown = call("/pins", {"action": "update", "id": "00000000-0000-0000-0000-000000000000", "scale": 2})
    check("贴图：更新不存在的 id → error", isinstance(unknown.get("error"), str), unknown)
    bad_action = call("/pins", {"action": "explode"})
    check("贴图：未知 action → error", isinstance(bad_action.get("error"), str), bad_action)
    bad_ocr = call("/pins/ocr", {"id": "00000000-0000-0000-0000-000000000000"})
    check("贴图：OCR 不存在的 id → error", isinstance(bad_ocr.get("error"), str), bad_ocr)
    # closeAll：建 2 张再全关
    first = call("/pins", {"action": "create", "path": red, "cx": center[0], "cy": center[1]})
    call("/pins", {"action": "create", "path": red, "cx": center[0] + 150, "cy": center[1]})
    check("贴图：多张可并存", call("/pins").get("count") == 2 and first.get("id"), first)
    out = call("/pins", {"action": "closeAll"})
    check("贴图：closeAll → 0", out.get("ok") is True and call("/pins").get("count") == 0, out)


# ---------- 节：悬浮球能力盘（v0.8.91 件 11） ----------

def pbkit(*args, timeout=20):
    """tools/pbkit.swift（现编译的独立小工具）：返回 (退出码, stdout JSON, stderr)。
    它是单独的进程——剪贴板的惰性数据万一读挂了，超时杀掉就是，不拖住套件。"""
    try:
        run = subprocess.run([PBKIT, *args], capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return -1, {}, "timeout"
    try:
        return run.returncode, json.loads(run.stdout or "{}"), (run.stderr or "").strip()
    except ValueError:
        return run.returncode, {}, (run.stderr or "").strip()


def wait_for(predicate, timeout=10.0, step=0.25):
    """轮询到 predicate 返回真值为止；超时回 None。"""
    deadline = time.time() + timeout
    while True:
        value = predicate()
        if value:
            return value
        if time.time() >= deadline:
            return None
        time.sleep(step)


def test_ball(origin):
    print("\n== 悬浮球能力盘 ==")
    catalog = call("/agentball/capabilities")
    items = catalog.get("capabilities") or []
    new = ["fullPageScreenshot", "pinClipboard", "recordGIF", "makeExplainer"]
    check("球：能力目录条数 = BallCapability.allCases（20）",
          catalog.get("count") == 20 and len(items) == 20, catalog.get("count"))
    check("球：本版四项新能力入盘且都有名字",
          all(any(c.get("id") == name and c.get("name") for c in items) for name in new),
          [c.get("id") for c in items])
    check("球：每项落在五个簇之一并带簇名",
          {c.get("cluster") for c in items} == {"capture", "create", "read", "download", "tools"}
          and all(c.get("clusterName") for c in items), sorted({str(c.get("cluster")) for c in items}))
    state = call("/agentball")
    slots = state.get("slots") or []
    check("球：排序表 = 全表（旧档只存过 16 项，新能力自动补齐）",
          sorted(slots) == sorted(str(c["id"]) for c in items), slots)
    was_enabled = bool(state.get("enabled"))
    try:
        # 全量盘（分簇布局）：能开；长什么样交给目测——/screenshot 只拍 webview、
        # 球盘是窗口上的覆盖层，这里整窗截一张留档（截不出来也照常往下走）。
        call("/agentball", {"enabled": True, "showsAll": True})
        call("/agentball", {"expanded": True})
        shown = call("/agentball")
        check("球：全量盘可开（expanded + showsAll）",
              shown.get("showsAll") is True and shown.get("expanded") is True, shown)
        time.sleep(1.5)
        key = next((w for w in call("/windows").get("windows") or [] if w.get("isKey")), None)
        if key and key.get("number"):
            shot = os.path.join(TMP, "ball-hub.png")
            subprocess.run(["screencapture", "-x", "-o", "-l", str(key["number"]), shot],
                           capture_output=True, timeout=20)
            if os.path.exists(shot) and os.path.getsize(shot) > 2000:
                print(f"  （全量盘整窗截图留档：{shot}）")
        call("/agentball", {"showsAll": False, "expanded": False})

        # 「贴图」：系统剪贴板先备份 → 放一张已知尺寸的图 → 球上触发 → /pins 多一张且
        # 尺寸一致 → 还原并核对指纹。备份不完整就不往下走（不动用户的剪贴板）。
        if not os.path.exists(PBKIT):
            built = subprocess.run(["swiftc", "-O", os.path.join(ROOT, "tools", "pbkit.swift"), "-o", PBKIT],
                                   capture_output=True, text=True)
            if built.returncode != 0:
                print(f"（剪贴板小工具编译失败，跳过「贴图」用例：{built.stderr[-200:]}）")
        code, saved, err = pbkit("save", os.path.join(TMP, "clipboard"))
        if code != 0:
            print(f"（剪贴板备份不完整，跳过「贴图」用例——没有改动剪贴板：{err}）")
        else:
            written = {}
            try:
                before_ids = {p.get("id") for p in call("/pins").get("pins") or []}
                clip = os.path.join(TMP, "ball-clip.png")
                make_png(clip, 96, 64, (0, 0, 255))
                code, written, err = pbkit("set-image", clip)
                check("球：剪贴板放入 96×64 测试图", code == 0, err)
                call("/agentball", {"perform": "pinClipboard"})
                fresh = wait_for(lambda: [p for p in call("/pins").get("pins") or []
                                          if p.get("id") not in before_ids])
                check("球：「贴图」读剪贴板 → /pins 多一张、像素尺寸 = 剪贴板里的图",
                      fresh is not None and len(fresh) == 1
                      and (fresh[0].get("pixelWidth"), fresh[0].get("pixelHeight")) == (96, 64), fresh)
                for pin in fresh or []:
                    # 立刻缩小挪开——别拿测试图挡在屏幕中央
                    call("/pins", {"action": "update", "id": pin["id"],
                                   "frame": {"x": 160, "y": 160, "w": 96, "h": 64}})
                    call("/pins", {"action": "close", "id": pin["id"]})
            finally:
                # 只在剪贴板还是我们写的那份时才还原：用户中途复制了别的，就以用户的为准。
                code, _, err = pbkit("restore", os.path.join(TMP, "clipboard"),
                                     "--expect-change", str(written.get("changeCount")))
                _, after, _ = pbkit("fingerprint")
                check("球：系统剪贴板已还原（类型与大小一致）",
                      code == 0 and after.get("types") == saved.get("types"), (code, err, after.get("types")))

        # 「整页截图」= 菜单同一条命令：存进设置里的截图目录、首张在当前标签打开。
        # 目录不在 /tmp 下就不触发——默认是 ~/Pictures（用户的真实目录）。
        folder = str(call("/settings").get("screenshotFolder") or "")
        # /tmp 的真实路径是 /private/tmp——两侧都取 realpath 再比。
        if not os.path.realpath(folder).startswith(os.path.realpath("/tmp") + os.sep):
            print(f"（截图目录是 {folder or '未知'}，不在 /tmp 下——不触发「整页截图」。隔离实例启动前先 "
                  f"defaults write me.siwi.Desire.automation desire.screenshotFolder.path -string {TMP}，"
                  "再带同一个 dataDir 启动；--fresh 会清隔离偏好域）")
        else:
            started = time.time()
            index = open_tab(f"{origin}/title?name=ball-fullpage")
            call("/agentball", {"perform": "fullPageScreenshot"})
            made = wait_for(lambda: [p for p in glob.glob(os.path.join(folder, "FullPage_*.png"))
                                      if os.path.getmtime(p) >= started - 1], timeout=30)
            check("球：「整页截图」→ 截图目录出现 FullPage_*.png", bool(made), folder)
            if made:
                produced_files.extend(made)
                tab = wait_for(lambda: next((t for t in call("/state").get("tabs") or []
                                             if t.get("index") == index and "FullPage_" in json.dumps(t)), None), timeout=8)
                check("球：首张在触发的那个标签里打开", tab is not None, [os.path.basename(p) for p in made])

        # 「讲解视频」= 交给 Agent（读完页面后调一次 makeExplainer）：先点一次「Agent 对话」
        # 注册会话，再触发 → 会话里多一条投递消息。隔离实例没有模型 Key，这一轮会失败，
        # 但投递本身看得见。
        # 投递文案是本地化的（中文系统上不是英文原文）——按本页标题认这条消息。
        marker = f"ball-explainer-{int(time.time())}"
        marker_index = open_tab(f"{origin}/title?name={marker}")
        titled = wait_for(lambda: marker in str(call("/page/url?" + urllib.parse.urlencode({"index": marker_index})).get("title", "")), timeout=8)
        call("/agentball", {"perform": "conversation"})
        if wait_for(lambda: "messages" in call("/agent/messages"), timeout=8) is None:
            print("（Agent 会话没注册上，跳过「讲解视频」投递用例）")
        elif titled is None:
            print("（带标记标题的页面没加载出来，跳过「讲解视频」投递用例）")
        else:
            before = {m.get("id") for m in call("/agent/messages").get("messages") or []}
            call("/agentball", {"perform": "makeExplainer"})
            handed = wait_for(lambda: next(
                (m for m in call("/agent/messages").get("messages") or []
                 if m.get("id") not in before and m.get("role") == "user"
                 and marker in str(m.get("content", ""))), None), timeout=6)
            check("球：「讲解视频」→ 向 Agent 投递一条本页讲解请求", handed is not None,
                  [m.get("role") for m in call("/agent/messages").get("messages") or []])
        print("（「录 GIF」未覆盖：选目标层没有桥侧取消入口，未授权时入口还会弹系统授权窗——归目测）")
    finally:
        call("/agentball", {"enabled": was_enabled, "showsAll": False, "expanded": False})


# ---------- 节：GIF 录制 ----------

def test_gif(origin):
    print("\n== GIF 录制 ==")
    status = call("/gif/status")
    check("GIF：状态回执含 recording/frames/elapsed/maxDuration",
          isinstance(status.get("recording"), bool) and "frames" in status and "elapsed" in status
          and status.get("maxDuration") == 30, status)
    before_partial, before_temp = gif_residue(TMP)
    out = call("/gif/start", {"title": "no-such-window-title-xyz"})
    if not status.get("screenRecording"):
        check("GIF：无屏幕录制权限时 /gif/start 明确报权限错误",
              isinstance(out.get("error"), str) and "permission" in out["error"].lower(), out)
        print("（未授权：真实录制链路未验证——系统设置 → 隐私与安全性 → 屏幕录制 → 勾选开发构建的 Desire，"
              "重启实例后补跑 python3 tests/capture-e2e.py gif）")
        return
    check("GIF：目标不存在回执 error", isinstance(out.get("error"), str) and out.get("error"), out)
    no_target = call("/gif/start", {})
    check("GIF：不给目标回执 error", isinstance(no_target.get("error"), str), no_target)
    idle_stop = call("/gif/stop")
    check("GIF：没在录制时 /gif/stop 回执 error", isinstance(idle_stop.get("error"), str), idle_stop)

    title = "capture-gif-target"
    index = open_tab(f"{origin}/animate")
    windows = call("/capture/windows").get("windows") or []
    target = next((w for w in windows if title in (w.get("title") or "")), None)
    check("GIF：列得到目标窗口", target is not None, [(w.get("title") or "")[:30] for w in windows][:6])
    out = call("/gif/record", {"title": title, "duration": 3, "fps": 10, "dir": TMP})
    check("GIF：录 3s 回执 ok + path/frames/width/height/bytes", out.get("ok") is True and isinstance(out.get("path"), str)
          and all(isinstance(out.get(k), int) and out.get(k) > 0 for k in ("frames", "width", "height", "bytes")), out)
    if out.get("ok"):
        info = parse_gif(out["path"])
        check("GIF：文件是合法 GIF（头可解析）", info is not None, out["path"])
        if info:
            check("GIF：帧数 = 3s @10fps（30±4，允许起步延迟）", 26 <= info["frames"] <= 34, info["frames"])
            check("GIF：无限循环（NETSCAPE loop = 0）", info["loop"] == 0, info["loop"])
            total = sum(info["delays"]) / 100
            check("GIF：逐帧延时合计 ≈ 录制时长（2.5–3.6s）", 2.5 <= total <= 3.6, total)
            check("GIF：回执帧数 = 文件帧数", out["frames"] == info["frames"], (out["frames"], info["frames"]))
            check("GIF：回执尺寸 = 文件逻辑屏幕尺寸",
                  (out["width"], out["height"]) == (info["width"], info["height"]), (out["width"], out["height"], info["width"], info["height"]))
            check("GIF：长边封顶 1280", max(info["width"], info["height"]) <= 1280, (info["width"], info["height"]))
        check("GIF：产物不是 .partial", out["path"].endswith(".gif") and not out["path"].endswith(".partial.gif"), out["path"])
        if os.path.exists(FFMPEG.replace("ffmpeg", "ffprobe")):
            probe = subprocess.run([FFMPEG.replace("ffmpeg", "ffprobe"), "-v", "error", "-select_streams", "v:0",
                                    "-show_entries", "stream=width,height", "-of", "json", out["path"]], capture_output=True)
            check("GIF：ffprobe 可解析", probe.returncode == 0 and b"width" in probe.stdout, probe.stderr[-200:])
    # 区域录制：目标窗口内缩 40pt 的一块
    if target:
        frame = target["frame"]
        region = {"x": frame["x"] + 40, "y": frame["y"] + 40, "w": frame["w"] - 80, "h": frame["h"] - 80}
        out = call("/gif/record", {"region": region, "duration": 1.5, "fps": 15, "dir": TMP})
        check("GIF：区域录制回执 ok", out.get("ok") is True and out.get("frames", 0) >= 10, out)
        info = parse_gif(out["path"]) if out.get("ok") else None
        check("GIF：区域产物尺寸不超区域 × 2 且长边 ≤ 1280",
              info is not None and info["width"] <= region["w"] * 2 + 2 and info["height"] <= region["h"] * 2 + 2
              and max(info["width"], info["height"]) <= 1280, info and (info["width"], info["height"]))
    # 取消：不留半成品、不留帧序列
    started = call("/gif/start", {"title": title, "dir": TMP})
    check("GIF：/gif/start 立即返回 ok", started.get("ok") is True, started)
    time.sleep(0.8)
    mid = call("/gif/status")
    check("GIF：录制中状态 recording=true 且已出帧", mid.get("recording") is True and mid.get("frames", 0) >= 3, mid)
    cancelled = call("/gif/cancel")
    time.sleep(0.5)
    after = call("/gif/status")
    partial, temp = gif_residue(TMP)
    check("GIF：取消后停止且无 .partial / 帧序列残留",
          cancelled.get("ok") is True and after.get("recording") is False
          and partial == before_partial and temp == before_temp, (partial, temp, before_temp))
    invalid = call("/gif/record", {"region": {"x": 1e9, "y": 1e9, "w": 100, "h": 100}, "duration": 1, "dir": TMP})
    check("GIF：不在任何屏幕上的区域回执 error", isinstance(invalid.get("error"), str), invalid)


# ---------- 节：右键菜单 ----------

def test_contextmenu(origin):
    print("\n== 右键菜单 ==")
    index = open_tab(f"{origin}/menu")
    check("右键：fixture 页加载", "capture-menu" in str(call("/page/url?" + urllib.parse.urlencode({"index": index})).get("title", "")))

    def right_click(selector, timeout=180):
        """在目标上合成 contextmenu 事件；返回 defaultPrevented。
        合成事件宿主只上报不拦（WebKit 本就不为它弹原生菜单）——True 只可能是
        页面自己的处理器拦的；宿主接没接看干跑记录。"""
        script = """
            (function () {
              var el = document.querySelector(%r);
              if (!el) { return 'missing'; }
              var ev = new MouseEvent('contextmenu', {bubbles: true, cancelable: true,
                                                       clientX: 20, clientY: 20, button: 2});
              el.dispatchEvent(ev);
              return ev.defaultPrevented;
            })()""" % selector
        return call("/execute", {"index": index, "js": script}, timeout=timeout).get("result")

    def targets():
        return (call("/contextmenu/last").get("targets") or [])

    call("/contextmenu/dryrun", {"on": True})
    try:
        before = len(targets())
        prevented = right_click("#field")
        check("右键：输入框放行原生菜单（不拦、不上报）",
              prevented is False and len(targets()) == before, (prevented, len(targets()) - before))
        check("右键：可编辑区放行原生菜单", right_click("#ce") is False and len(targets()) == before)
        check("右键：canvas（应用型画布）放行原生菜单", right_click("#cv") is False and len(targets()) == before)

        prevented = right_click("#plain")
        rows = targets()
        page = rows[-1] if len(rows) == before + 1 else {}
        check("右键：页面空白处接管并上报（全空目标；合成事件不拦、trusted=false）",
              prevented is False and len(rows) == before + 1 and page.get("trusted") is False
              and page.get("selection", "x") == "" and page.get("linkUrl", "x") == ""
              and page.get("imageUrl", "x") == "",
              (prevented, page))
        check("右键：空白处 = 返回/前进/重新加载/共享/整页 PNG/整页 PDF/讲解视频/打印/检查元素",
              page.get("ids") == ["page.back", "page.forward", "page.reload", "page.share", "page.fullPagePNG",
                                  "page.fullPagePDF", "page.makeExplainer", "page.print", "page.inspect"], page.get("ids"))

        prevented = right_click("#lnk")
        rows = targets()
        link = rows[-1] if len(rows) == before + 2 else {}
        check("右键：链接被拦并上报链接地址", len(rows) == before + 2 and str(link.get("linkUrl", "")).endswith("/menu-target"),
              (prevented, link))
        check("右键：链接 = 复制 Markdown/新标签/新窗口/复制地址/共享/发到手机",
              link.get("ids") == ["link.copyMarkdown", "link.openNewTab", "link.openNewWindow",
                                  "link.copyAddress", "link.share", "link.sendToPhone"], link.get("ids"))

        js(index, "window.getSelection().selectAllChildren(document.getElementById('plain')); 'ok'")
        prevented = right_click("#plain")
        rows = targets()
        selection = rows[-1] if len(rows) == before + 3 else {}
        check("右键：有选区时上报选区", len(rows) == before + 3 and "plain paragraph" in str(selection.get("selection", "")),
              (prevented, selection.get("selection")))
        check("右键：选区 = 复制 Markdown/搜索/翻译/共享/发到手机/工具箱",
              selection.get("ids") == ["selection.copyMarkdown", "selection.search", "selection.translate",
                                       "selection.share", "selection.sendToPhone", "selection.toolbox"],
              selection.get("ids"))
        js(index, "window.getSelection().removeAllRanges(); 'ok'")

        # 图片：fixture 的 /pic.png 不是真图片（浏览器不解码也不影响右键目标判定）
        prevented = right_click("#pic")
        rows = targets()
        image = rows[-1] if len(rows) == before + 4 else {}
        check("右键：图片被拦并上报图片地址", len(rows) == before + 4 and str(image.get("imageUrl", "")).endswith("/pic.png"),
              (prevented, image))
        check("右键：图片 = 编辑/Agent 修图/反搜/新标签/复制地址/复制图片/存储/共享/加入 VideoPro/加入白板/贴到屏幕/发到手机",
              image.get("ids") == ["image.edit", "image.agentFix", "image.reverseSearch", "image.openNewTab",
                                   "image.copyAddress", "image.copy", "image.saveAs", "image.share",
                                   "image.addToVideoPro", "image.addToWhiteboard", "image.pin",
                                   "image.sendToPhone"], image.get("ids"))

        entries = call("/contextmenu/entries?" + urllib.parse.urlencode({"imageUrl": "https://a.com/x.png"}))
        titles = entries.get("titles") or {}
        check("右键：条目桥端点回当前语言文案（每个 id 都有非空文案）",
              entries.get("ids") == image.get("ids") and all(str(v).strip() for v in titles.values()),
              titles)

        # 页面自己处理过的右键，宿主不接管。190 套件的现场（v0.8.91 实测回退）：
        # Agent 的 rightClick 走真实事件链，fixture 自己 preventDefault 了，宿主仍在
        # 捕获阶段抢先弹菜单——模态跟踪，主队列停摆，桥失联 7 分钟。
        def page_handles(register, remove):
            js(index, register)
            try:
                mark = len(targets())
                cancelled = right_click("#plain")
            finally:
                js(index, remove)
            return cancelled, len(targets()) - mark

        cancelled, added = page_handles(
            "document.getElementById('plain').addEventListener('contextmenu', window.__cmA = function (e) { e.preventDefault(); }); 'ok'",
            "document.getElementById('plain').removeEventListener('contextmenu', window.__cmA); 'ok'")
        check("右键：页面在元素上自己处理（preventDefault）→ 宿主不接管",
              cancelled is True and added == 0, (cancelled, added))

        # window 上的处理器晚于注入脚本注册：宿主的决定必须排在整条派发路径的末尾。
        cancelled, added = page_handles(
            "window.addEventListener('contextmenu', window.__cmB = function (e) { e.preventDefault(); }); 'ok'",
            "window.removeEventListener('contextmenu', window.__cmB); 'ok'")
        check("右键：页面在 window 上自己处理（晚注册的冒泡监听）→ 宿主不接管",
              cancelled is True and added == 0, (cancelled, added))

        cancelled, added = page_handles(
            "document.getElementById('plain').addEventListener('contextmenu', window.__cmC = function (e) { e.stopPropagation(); }); 'ok'",
            "document.getElementById('plain').removeEventListener('contextmenu', window.__cmC); 'ok'")
        check("右键：页面 stopPropagation → 宿主不接管", cancelled is False and added == 0, (cancelled, added))

        cancelled, added = page_handles(
            "window.__cmRan = 0; document.getElementById('plain').addEventListener('contextmenu', window.__cmD = function () { window.__cmRan++; }); 'ok'",
            "document.getElementById('plain').removeEventListener('contextmenu', window.__cmD); 'ok'")
        ran = js(index, "window.__cmRan")
        check("右键：页面处理器不拦 → 宿主照常接管", cancelled is False and added == 1 and ran == 1, (cancelled, added, ran))

        # 非干跑：合成事件不弹菜单。弹了就是模态跟踪——紧跟的桥调用会挂到超时。
        call("/contextmenu/dryrun", {"on": False})
        right_click("#plain", timeout=8)
        right_click("#pic", timeout=8)
        try:
            state = call("/state", timeout=5)
            alive = isinstance(state, dict) and "tabs" in state
            detail = ""
        except Exception as exc:  # noqa: BLE001 — 失败形态就是超时
            alive, detail = False, repr(exc)
        check("右键：非干跑下合成右键不弹菜单（桥 5 秒内应答）", alive, detail)
    finally:
        call("/contextmenu/dryrun", {"on": False})


# ---------- 节：出声标签中心 ----------

def test_audio(origin):
    print("\n== 出声标签中心 ==")
    host = "127.0.0.1"
    call("/site-settings/autoplay", {"host": host, "mode": "allow"})
    opened = []

    def is_paused(index):
        return js(index, "(function(){var a=document.getElementById('a');return a?a.paused:'missing'})()")

    def wait_for(predicate, limit=12):
        deadline = time.time() + limit
        value = None
        while time.time() < deadline:
            try:
                value = predicate()
                if value:
                    return value
            except OSError:
                pass
            time.sleep(0.4)
        return value

    try:
        first = open_tab(f"{origin}/tone?n=first")
        opened.append(first)
        check("出声：自动播放的标签进入出声列表", wait_for(
            lambda: first in [row.get("index") for row in call("/media/audio").get("audible") or []]) is not None)
        second = open_tab(f"{origin}/tone?n=second")
        opened.append(second)
        check("出声：两个标签同时出声 → 列 2 条", wait_for(
            lambda: len(call("/media/audio").get("audible") or []) == 2) is not None)
        audio = call("/media/audio")
        order = [row.get("index") for row in audio.get("audible") or []]
        check("出声：最近访问的在前，媒体键目标 = 它", order == [second, first] and audio.get("target") == second, audio)

        call("/media/pause", {"index": first})
        check("出声：暂停指定标签 → 页面 paused", wait_for(lambda: is_paused(first) is True) is True)
        check("出声：暂停后它离开出声列表", wait_for(
            lambda: [row.get("index") for row in call("/media/audio").get("audible") or []] == [second]) is not None)

        key = call("/media/key", {})
        check("媒体键：播放/暂停 → 最近出声标签 paused（handled=true）",
              key.get("handled") is True and wait_for(lambda: is_paused(second) is True) is True, key)
        check("媒体键：暂停后出声列表为空", wait_for(lambda: call("/media/audio").get("count") == 0) is not None)
        key = call("/media/key", {})
        check("媒体键：再按一次 → 同一标签恢复播放（paused 翻转回来）",
              key.get("handled") is True and wait_for(lambda: is_paused(second) is False) is True, key)

        call("/command", {"name": "muteAllTabs"})
        muted = {i: t.get("muted") for i, t in enumerate(call("/state").get("tabs") or []) if i in opened}
        check("静音：全部静音后 Tab 状态 muted=true", muted == {first: True, second: True}, muted)
        call("/command", {"name": "unmuteAllTabs"})
        muted = {i: t.get("muted") for i, t in enumerate(call("/state").get("tabs") or []) if i in opened}
        check("静音：取消静音后 muted=false", muted == {first: False, second: False}, muted)

        call("/command", {"name": "pauseAllTabs"})
        check("暂停全部标签：两个页面都 paused、出声列表清空",
              wait_for(lambda: is_paused(first) is True and is_paused(second) is True
                       and call("/media/audio").get("count") == 0) is not None)

        for index in sorted(opened, reverse=True):
            try:
                call("/close-tab", {"index": index}, timeout=20)
            except OSError:
                pass
            created_tabs.discard(index) if hasattr(created_tabs, "discard") else None
        opened = []
        time.sleep(0.8)
        key = call("/media/key", {})
        check("媒体键：没有可暂停/可恢复的标签 → 不拦（handled=false，交给系统）", key.get("handled") is False, key)
    finally:
        for index in sorted(opened, reverse=True):
            try:
                call("/close-tab", {"index": index}, timeout=20)
            except OSError:
                pass
            if index in created_tabs:
                created_tabs.remove(index)
        call("/site-settings/autoplay", {"host": host, "mode": "follow"})


def main():
    if not guard_single_dev_instance():
        return 2
    if not activate():
        print("激活自检失败：Desire 不在前台（isActive=false）——整页截图依赖 WKWebView。"
              "恢复：osascript -e 'tell application \"Desire\" to activate' 后重跑。")
        return 2
    origin = start_fixture()
    try:
        if SECTION in ("all", "fullpage"):
            test_fullpage(origin)
        if SECTION in ("all", "window"):
            test_window(origin)
        if SECTION in ("all", "pins"):
            test_pins(origin)
        if SECTION in ("all", "ball"):
            test_ball(origin)
        if SECTION in ("all", "gif"):
            test_gif(origin)
        if SECTION in ("all", "contextmenu"):
            test_contextmenu(origin)
        if SECTION in ("all", "audio"):
            test_audio(origin)
    finally:
        close_tabs()
        for path in produced_files:
            if os.path.exists(path):
                os.remove(path)
        if server:
            server.shutdown()
    failed = [name for name, ok in res if not ok]
    print(f"\n捕获 E2E：{len(res)} 项，失败 {len(failed)} 项")
    for name in failed:
        print(f"  - {name}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
