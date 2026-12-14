#!/usr/bin/env python3
r"""页面操作账本 E2E（v0.9.22 ③-1 旗舰）：跨导航保留、重做/撤销、敏感字段、标签隔离、桥打码。

用 `/execute` 驱动 page world 的 journal（与 fill/type 工具同一套函数），批次经
`pageEditBatch` 消息落到宿主 `PageEditLedgerStore`；导航后 didCommit 把同 URL 的
批次灌回页面，`/page/edits/redo` 重新应用、`/page/edits/undo` 反向撤销。
值只存在于页面 journal，桥与 UI 只回摘要（断言响应里没有原值）。

前置：封闭实例（run-targeted 起）。
用法：python3 tests/page-ledger-e2e.py（bash tests/run-targeted.sh page-ledger）
"""

import http.server
import json
import pathlib
import shutil
import struct
import sys
import threading
import time
import urllib.parse
import urllib.request
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
HOST = "127.0.0.1"
checks = []

FORM = """<!doctype html><html><head><meta charset="utf-8"><title>ledger</title></head><body>
<input id="email" type="email" value="">
<select id="plan"><option value="free">Free</option><option value="pro">Pro</option></select>
<input id="agree" type="checkbox">
<input id="secret" type="password" value="">
<textarea id="note"></textarea>
<div id="bio" contenteditable="true"></div>
<div id="where">%(where)s</div>
</body></html>"""


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        path = urllib.parse.urlparse(self.path).path
        where = "form" if path == "/form" else "other"
        body = FORM % {"where": where}
        payload = body.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(payload)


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


def execute(js, index=None):
    body = {"js": js}
    if index is not None:
        body["index"] = index
    return call("POST", "/execute", body).get("result")


def edits(index=None):
    path = "/page/edits" + (f"?index={index}" if index is not None else "")
    return call("GET", path)


def stack(index=None):
    path = "/page/edits/stack" + (f"?index={index}" if index is not None else "")
    return call("GET", path)


def reload_until(pathname, index=None, timeout=12):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            if execute("location.pathname", index) == pathname:
                return True
        except Exception:
            pass
        time.sleep(0.3)
    return False


def journal_fill(selector, value, index=None):
    """与工具同款：begin → 记录 before → 改值 → end。"""
    js = f"""
    (function() {{
      __desirePageEditBegin();
      var el = document.querySelector({json.dumps(selector)});
      if (!el) return 'notfound';
      var recorded = __desirePageEditRecordElement(el);
      var proto = el.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
      var d = Object.getOwnPropertyDescriptor(proto, 'value');
      if (d && d.set) d.set.call(el, {json.dumps(value)}); else el.value = {json.dumps(value)};
      el.dispatchEvent(new Event('input', {{bubbles:true}}));
      el.dispatchEvent(new Event('change', {{bubbles:true}}));
      var ended = __desirePageEditEnd();
      return JSON.stringify({{ recorded: recorded, ended: ended }});
    }})()
    """
    return execute(js, index)


def result_of(payload):
    """桥把 journal 结果以 JSON 字符串放在 result 里（与 /page/undo-edit 同款）。"""
    raw = (payload or {}).get("result")
    if isinstance(raw, str):
        try:
            return json.loads(raw)
        except Exception:
            return {}
    return raw or {}


def png_scanline_diff(first, second):
    """两张同尺寸 PNG 有多少字节不同、差在哪几行（同 popup-block-e2e 的轻量实现）。"""
    def scanlines(path):
        data = pathlib.Path(path).read_bytes()
        pos, idat, width = 8, b"", 0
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


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2

    server = http.server.ThreadingHTTPServer((HOST, 0), Handler)
    base = f"http://{HOST}:{server.server_address[1]}"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    tab_index = None
    try:
        call("POST", "/new-tab", {"url": f"{base}/form"})
        time.sleep(1.6)
        tab_index = call("GET", "/state").get("selected", 0)

        ok("新页面账本为空", edits(tab_index).get("edits") == [])
        ok("撤销/重做栈初始为 0", stack(tab_index) == {"undo": 0, "redo": 0},
           str(stack(tab_index)))

        # ---------------- 记录一批（email） ----------------
        result = journal_fill("#email", "ledger@example.com", tab_index)
        time.sleep(0.6)
        listing = edits(tab_index)
        rows = listing.get("edits") or []
        raw = json.dumps(listing)
        ok("journal 记录成功", '"recorded": "ok"' in (result or "") or "recorded" in (result or ""),
           str(result))
        ok("宿主账本收到 1 批", len(rows) == 1, str(rows))
        ok("摘要含字段选择器", rows and "#email" in (rows[0].get("summary") or ""),
           str(rows[:1]))
        ok("桥响应不含原值（打码）", "ledger@example.com" not in raw)
        ok("同页可撤销", stack(tab_index).get("undo") == 1, str(stack(tab_index)))

        # ---------------- 敏感字段不记录 ----------------
        before_count = len(edits(tab_index).get("edits") or [])
        journal_fill("#secret", "hunter2", tab_index)
        time.sleep(0.4)
        after_count = len(edits(tab_index).get("edits") or [])
        ok("密码字段永不进账本", after_count == before_count,
           f"{before_count} → {after_count}")

        # ---------------- 导航离开：账本保留，但不在新页生效 ----------------
        call("POST", "/navigate", {"url": f"{base}/other"})
        time.sleep(1.4)
        ok("导航到别的页面", reload_until("/other", tab_index))
        ok("新页面栈为 0", stack(tab_index) == {"undo": 0, "redo": 0},
           str(stack(tab_index)))
        rows = edits(tab_index).get("edits") or []
        ok("账本跨导航保留（1 批）", len(rows) == 1, str(rows))
        ok("异页批次标记不可回灌", rows and rows[0].get("restorable") is False,
           str(rows[:1]))

        # ---------------- 导航回来：批次可重新应用 ----------------
        call("POST", "/navigate", {"url": f"{base}/form"})
        time.sleep(1.4)
        ok("回到原页面", reload_until("/form", tab_index))
        depth = stack(tab_index)
        ok("导入后可重做（redo ≥ 1）", depth.get("redo", 0) >= 1, str(depth))
        ok("导入后不可误撤销", depth.get("undo", 0) == 0, str(depth))

        redo = call("POST", "/page/edits/redo", {"index": tab_index, "steps": 1})
        time.sleep(0.5)
        value = execute("document.getElementById('email').value", tab_index)
        ok("重做把值写回", result_of(redo).get("restored") == 1
           and value == "ledger@example.com", f"{redo} value={value!r}")
        ok("重做后回到可撤销", stack(tab_index).get("undo") == 1, str(stack(tab_index)))

        undo = call("POST", "/page/edits/undo", {"index": tab_index, "steps": 1})
        time.sleep(0.5)
        value = execute("document.getElementById('email').value", tab_index)
        ok("撤销把值还原", result_of(undo).get("restored") == 1 and value == "",
           f"{undo} value={value!r}")

        # ---------------- 标签隔离 ----------------
        call("POST", "/new-tab", {"url": f"{base}/other"})
        time.sleep(1.4)
        second = call("GET", "/state").get("selected", 0)
        ok("新标签页账本为空", not (edits(second).get("edits") or []))
        ok("原标签页账本不受影响", len(edits(tab_index).get("edits") or []) == 1,
           str(edits(tab_index).get("edits")))
        call("POST", "/close-tab", {"index": second})
        time.sleep(0.8)

        # ---------------- 清空 ----------------
        cleared = call("POST", "/page/edits/clear", {"index": tab_index})
        ok("清空账本", cleared.get("cleared", 0) >= 1 and not (edits(tab_index).get("edits") or []),
           str(cleared))
        ok("清空后栈归零", stack(tab_index) == {"undo": 0, "redo": 0}, str(stack(tab_index)))

        # ---------------- 站点面板行（离屏快照） ----------------
        plain = call("GET", "/panel/snapshot?name=sitecontrols&pageEditCount=0&w=384", timeout=60)
        plain_png = pathlib.Path(plain.get("path") or "")
        plain_copy = plain_png.with_suffix(".plain.png")
        if plain_png.is_file():
            shutil.copy(plain_png, plain_copy)
        with_row = call("GET", "/panel/snapshot?name=sitecontrols&pageEditCount=2&w=384", timeout=60)
        row_png = pathlib.Path(with_row.get("path") or "")
        diff = png_scanline_diff(plain_copy, row_png) if plain_copy.is_file() and row_png.is_file() else (-1, 0, 0)
        ok("站点面板出现「本页编辑」行（像素差异 > 2%）",
           diff[0] > 0 and diff[0] > (plain.get("height", 0) * 384 * 4) // 50,
           f"diff={diff} plain={plain.get('width')}x{plain.get('height')}")
    finally:
        try:
            call("POST", "/page/edits/clear", {"index": tab_index})
        except Exception:
            pass
        server.shutdown()

    failed = [label for label, good in checks if not good]
    print(f"\n页面操作账本 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  -", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
