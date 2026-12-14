#!/usr/bin/env python3
r"""弹窗拦截 E2E（v0.9.21 ①-1）：引擎拦无手势的 window.open + 站点规则 + 已拦截计数。

判据来自 spike（独立 WKWebView 小程序，结论在规划稿 ①-1）：
  (a) javaScriptCanOpenWindowsAutomatically = false 时，无手势的 window.open（加载即开、
      延时再开）与合成的 <a target=_blank> 点击都被引擎拦掉；点击触发的照常开。
  (b) 视图创建之后再改这个偏好立即生效——站点 allow / 设置开关都不用刷新。
  (c) 点击之后的异步回调里再开窗：fetch 之后能开；XHR 之后、1 秒以上的定时器之后被拦
      （所以设置默认关）。应用里比小程序多拦一类：fetch 之后**读了响应体**（text / json）
      再开窗也被拦——DevTools 网络监控（network-monitor.js）会 response.clone() 采集响应体，
      克隆出的分流让手势传不进后续回调（独立小程序里装上同款包装即可复现）。已知限制，
      记在规划稿的候补池。

被引擎拦掉的弹窗没有宿主回调，页面只看得到 window.open 返回 null——靠页面探针计数
（popup-probe.js）；站点规则 deny 时引擎保持放行，由宿主精确计数。target=_blank 链接走
导航策略里的"开标签"捷径，不经过开窗决策树——站点规则在那条捷径上同样生效。

点击是带用户手势的脚本点击：`POST /execute` 走 evaluateJavaScript，脚本在用户手势里执行
（navigator.userActivation.isActive 为真），元素 `.click()` 触发的处理器因此带手势。真实 NSEvent
（POST /editor/synthetic）到不了 SwiftUI 宿主里的网页视图，原因没查清——那条路径只在 spike 的
独立小程序里验证过。全程不需要前台，锁屏下也跑得了。

被测页必须始终是**选中的标签**：切到后台后它的网页视图不再挂导航 / 开窗委托（既不开窗也
不计数）；页面合成点击开出的新标签会抢走选中，所以每一步先切回来。"开没开出来"按夹具服务
收到几次 /popup 请求算，不看窗口列表（弹窗 2.5 秒后自己关，数窗口会被时机带偏）。
会开关「拦截弹窗」设置并写本机回环地址的站点规则，收尾还原。
前置：封闭实例（run-targeted 起）。
用法：python3 tests/popup-block-e2e.py（bash tests/run-targeted.sh popup-block）
"""

import http.server
import json
import pathlib
import struct
import subprocess
import sys
import threading
import zlib
import time
import urllib.parse
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
HOST = "127.0.0.1"
OPEN = "window.open('/popup','oauth','width=500,height=600')"
PAGE = """<!doctype html><html><head><meta charset="utf-8"><title>popup-e2e</title><style>
button,a{display:block;width:300px;height:30px;margin:4px}</style></head><body>
<button id="sync" onclick="window.open('/popup','_blank')">sync</button>
<a id="link" target="_blank" href="/popup">link</a>
<button id="fetchNoBody" onclick="fetch('/token?ms=300').then(()=>%s)">fetchNoBody</button>
<button id="fetchBody" onclick="fetch('/token?ms=300').then(r=>r.text()).then(()=>%s)">fetchBody</button>
<button id="x300" onclick="var x=new XMLHttpRequest();x.open('GET','/token?ms=300');x.onload=function(){%s};x.send()">x300</button>
<button id="t1500" onclick="setTimeout(()=>%s,1500)">t1500</button>
<script>
%s
setTimeout(function () {
  %s
  var a = document.createElement('a'); a.target = '_blank'; a.href = '/popup';
  document.body.appendChild(a); a.click();
}, 2500);
</script></body></html>""" % ((OPEN,) * 6)
# 开出来的弹窗 / 标签 2.5 秒后自己关。
POPUP = """<!doctype html><html><head><meta charset="utf-8"><title>popup-e2e-child</title></head>
<body>popup<script>setTimeout(function () { window.close(); }, 2500);</script></body></html>"""
SUSTAINED_SECONDS = 1.0
# 夹具服务每次收到 /popup 请求的时间：每个开出来的窗口 / 标签都加载它一次。
POPUP_HITS = []
# 被测标签的地址（带本轮独有的记号）：/state 的标签行没有 id，按地址找回自己那一个。
MY_URL = ""
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        path = urllib.parse.urlparse(self.path).path
        if path == "/page":
            body = PAGE.encode()
        elif path == "/popup":
            POPUP_HITS.append(time.time())
            body = POPUP.encode()
        elif path == "/token":
            time.sleep(0.3)
            body = b"ok"
        else:
            body = b"not found"
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)


def popup_hits_since(mark):
    return sum(1 for t in POPUP_HITS if t > mark)


def tab_count():
    return len(call("GET", "/state").get("tabs") or [])


def execute(js, index):
    return call("POST", "/execute", {"js": js, "index": index}).get("result")


def my_index():
    state = call("GET", "/state")
    return next((i for i, t in enumerate(state.get("tabs") or [])
                 if (t.get("url") or "").startswith(MY_URL)), -1)


def blocked():
    return call("GET", f"/popups/blocked?index={my_index()}")


def set_setting(enabled):
    return call("POST", "/settings/popup-block", {"enabled": enabled}).get("enabled")


def set_rule(decision):
    """decision: allow / deny / ask（ask = 删规则）。"""
    call("POST", "/permissions", {"host": HOST, "type": "popups", "decision": decision})


def close_extra_tabs():
    """关掉夹具页开出来的标签（按内容认，不碰别的）；被测标签靠地址找回。"""
    for _ in range(8):
        state = call("GET", "/state")
        extra = next((i for i, t in enumerate(state.get("tabs") or [])
                      if not (t.get("url") or "").startswith(MY_URL)
                      and ("/popup" in (t.get("url") or "") or "popup-e2e-child" in (t.get("title") or ""))), None)
        if extra is None:
            return
        call("POST", "/close-tab", {"index": extra})
        time.sleep(0.3)


def focus_mine():
    """被测标签回到选中：它的网页视图只有被选中（挂在窗口里）时才挂导航 / 开窗委托。"""
    close_extra_tabs()
    index = my_index()
    if call("GET", "/state").get("selected") != index:
        call("POST", "/switch-tab", {"index": index})
        time.sleep(0.6)
    return index


def quiet():
    """等弹窗自己收掉（2.5 秒）、多出来的标签关掉，被测标签回到选中。"""
    time.sleep(3.0)
    return focus_mine()


def load_page():
    """回到夹具页，等页面自己的那几次开窗尝试都发生完（2.5 秒那一批之后）。"""
    index = focus_mine()
    call("POST", "/navigate", {"url": MY_URL, "index": index})
    deadline = time.time() + 6
    while time.time() < deadline:
        time.sleep(0.2)
        tabs = call("GET", "/state").get("tabs") or []
        if index < len(tabs) and not tabs[index].get("loading"):
            break
    time.sleep(3.6)


def click(selector):
    """带用户手势的点击（见文件头）。"""
    execute(f"document.querySelector('{selector}').click(); 'clicked'", my_index())
    time.sleep(1.2)


def png_scanline_diff(first, second):
    """两张同尺寸 PNG 有多少字节不同、差在哪几行（直接比解压后的扫描线数据，不用反过滤）。"""
    def scanlines(path):
        data = pathlib.Path(path).read_bytes()
        pos, idat = 8, b""
        while pos < len(data):
            length, kind = struct.unpack(">I4s", data[pos:pos + 8])
            if kind == b"IHDR":
                width = struct.unpack(">I", data[pos + 8:pos + 12])[0]
            elif kind == b"IDAT":
                idat += data[pos + 8:pos + 8 + length]
            pos += 12 + length
        return width * 4 + 1, zlib.decompress(idat)
    stride, a = scanlines(first)
    stride_b, b = scanlines(second)
    if stride != stride_b or len(a) != len(b):
        return -1, 0, 0
    rows = {i // stride for i in range(len(a)) if a[i] != b[i]}
    return sum(1 for i in range(len(a)) if a[i] != b[i]), min(rows, default=0), max(rows, default=0)


def instance_active():
    try:
        return bool(call("GET", "/state", timeout=5).get("isActive"))
    except Exception:
        return False


def return_foreground():
    try:
        target = (call("GET", "/state", timeout=5).get("focus") or {}).get("from")
    except Exception:
        return
    if target and target != "com.apple.loginwindow":
        subprocess.run(["open", "-b", target], capture_output=True, timeout=15)


# 不抢前台的闸（口径同 ui-tails / job-chain）：盯的是**占住**——连续超过 1 秒才算。
_activation = {"since": None, "sustained": None}


def watch_activation(stop):
    while not stop[0]:
        if instance_active():
            if _activation["since"] is None:
                _activation["since"] = time.time()
            elif _activation["sustained"] is None \
                    and time.time() - _activation["since"] > SUSTAINED_SECONDS:
                _activation["sustained"] = time.strftime("%H:%M:%S")
                return_foreground()
        else:
            _activation["since"] = None
        time.sleep(0.15)


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    global MY_URL
    server = http.server.ThreadingHTTPServer((HOST, 0), Handler)
    MY_URL = f"http://{HOST}:{server.server_address[1]}/page?run={int(time.time() * 1000)}"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    watch_stop = [False]
    watcher = threading.Thread(target=watch_activation, args=(watch_stop,), daemon=True)
    watcher.start()

    def cleanup():
        try:
            set_setting(False)
            set_rule("ask")
        except Exception:
            pass

    cleanup()
    try:
        call("POST", "/new-tab", {"url": MY_URL})
        time.sleep(4.0)
        quiet()
        # 每次计数从这里往后数 /popup 请求。
        mark = [time.time()]

        def check_reload(label, want_hits, extra, note=""):
            """重新加载夹具页。want_hits = (至少, 至多) 个开出来的窗口 / 标签；extra 断言策略状态。"""
            mark[0] = time.time()
            load_page()
            hits, state = popup_hits_since(mark[0]), blocked()
            ok(label, want_hits[0] <= hits <= want_hits[1] and extra(state),
               f"opened={hits} state={state}" + (f" {note}" if note else ""))

        def allowing(s):
            return s.get("blocked") == 0 and s.get("gesturelessAllowed") is True

        # 页面自己会试三次：window.open ×2 + 合成的 target=_blank 点击 ×1。
        # WebKit 偶发在委托前短路页面加载后的**首个**无手势 window.open，所以放行时是 2–3 个。
        # ---------------- 默认：设置关 ----------------
        ok("默认不拦：设置是关的", call("GET", "/settings/popup-block").get("enabled") is False)
        check_reload("默认放行：页面加载即开的弹窗照开、不计数", (2, 3), allowing)
        quiet()

        # ---------------- 设置开 ----------------
        ok("打开设置", set_setting(True) is True)
        tabs_clean = tab_count()
        check_reload("设置开后：加载即开 / 延时再开的都被拦，探针计到数", (0, 0),
                     lambda s: s.get("blocked") == 2 and s.get("gesturelessAllowed") is False)
        ok("无手势的合成链接点击也被拦（引擎层，不开标签）", tab_count() == tabs_clean)

        for label, selector, opens in (
                ("点击触发的照常开", "#sync", True),
                ("点击后 fetch、不读响应体再开窗：照常开（spike (c)：fetch 保留手势）", "#fetchNoBody", True),
                ("点击后 fetch、读完响应体再开窗：被拦并计数（网络监控克隆响应体切断了手势传递，已知限制）",
                 "#fetchBody", False),
                ("点击后 XHR 再开窗：被拦并计数", "#x300", False),
                ("点击后 1.5 秒的定时器再开窗：被拦并计数", "#t1500", False)):
            count_before = blocked().get("blocked")
            mark[0] = time.time()
            click(selector)
            if "1.5 秒" in label:
                time.sleep(1.3)
            hits = popup_hits_since(mark[0])
            counted = blocked().get("blocked") - count_before
            ok(label, (hits == 1) == opens and (counted == 1) != opens,
               f"opened={hits} blocked +{counted}")
            quiet()

        tabs_before = tab_count()
        click("#link")
        ok("点击 target=_blank 链接照常开标签", tab_count() == tabs_before + 1,
           f"tabs {tabs_before}→{tab_count()}")
        quiet()

        # ---------------- 本站始终允许 ----------------
        allow = call("POST", "/popups/allow", {"host": HOST})
        ok("POST /popups/allow 写入站点 allow 规则", allow.get("ok") is True and allow.get("rule") == "allow",
           json.dumps(allow, ensure_ascii=False))
        check_reload("站点 allow 压过设置：设置不用关，重新打开就放行、不计数", (2, 3),
                     lambda s: allowing(s) and s.get("siteRule") == "allow")
        quiet()

        # ---------------- 设置关 ----------------
        set_rule("ask")
        ok("关掉设置", set_setting(False) is False)
        check_reload("设置关掉后恢复默认放行", (2, 3), allowing)
        quiet()

        # ---------------- 站点规则 deny ----------------
        # 三次尝试全部走到宿主、各计一次（target=_blank 的那次在"开标签"捷径上被拦）。
        def denying(s):
            return s.get("blocked") == 3 and s.get("siteBlocked") is True

        set_rule("deny")
        check_reload("站点 deny 仍优先：window.open 与 target=_blank 全部拦下，由宿主精确计数", (0, 0), denying)
        set_setting(True)
        check_reload("站点 deny + 设置开：引擎保持放行，计数不翻倍", (0, 0),
                     lambda s: denying(s) and s.get("gesturelessAllowed") is True)

        set_rule("ask")
        check_reload("撤销 deny、设置仍开：回到引擎拦 + 探针计数", (0, 0),
                     lambda s: s.get("blocked") == 2 and s.get("siteBlocked") is False
                     and s.get("gesturelessAllowed") is False)

        # ---------------- 站点面板的「已拦截」一行（离屏快照，不需要屏幕） ----------------
        # 带行 / 不带行各拍一张（离屏宿主是固定高度的框，高矮看不出来）：两张图的差别
        # 只能来自这一行，所以要求它们确实不同、且差异占满一行的高度。
        plain = call("GET", "/panel/snapshot?name=sitecontrols&popupBlocks=0&w=384", timeout=60)
        plain_png = pathlib.Path(plain.get("path") or "")
        plain_bytes = plain_png.read_bytes() if plain_png.is_file() else b""
        with_row = call("GET", "/panel/snapshot?name=sitecontrols&popupBlocks=3&w=384", timeout=60)
        row_png = pathlib.Path(with_row.get("path") or "")
        changed, first, last = (-1, 0, 0)
        if plain_bytes and row_png.is_file():
            plain_png.with_suffix(".plain.png").write_bytes(plain_bytes)
            changed, first, last = png_scanline_diff(plain_png.with_suffix(".plain.png"), row_png)
        ok("站点面板离屏快照带得上「已拦截」一行",
           len(plain_bytes) > 1000 and row_png.is_file() and changed > 200 and last - first >= 16,
           f"changed bytes={changed} rows {first}–{last}")
        ok("全程没有占住前台", _activation["sustained"] is None, _activation["sustained"])
    finally:
        watch_stop[0] = True
        watcher.join(timeout=3)
        cleanup()
        server.shutdown()
        try:
            if my_index() >= 0:
                call("POST", "/close-tab", {"index": my_index()})
        except Exception:
            pass

    failed = [label for label, good in checks if not good]
    print(f"\n弹窗拦截 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  -", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
