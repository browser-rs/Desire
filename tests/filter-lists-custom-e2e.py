#!/usr/bin/env python3
r"""自定义过滤列表 E2E（v0.9.29 ①-1）。

URL 订阅（ABP 转换 + WKContentRuleList）与本地 .txt/.abp 导入 → 页面元素隐藏/
图片请求拦截 → 关闭/开启/刷新 → 删除只移除该列表规则 → 非法输入/HTML/编译失败
保留定义与错误 → filterlists 离屏快照。

前置：封闭实例（run-targeted 起）。不占前台。
用法：python3 tests/filter-lists-custom-e2e.py（bash tests/run-targeted.sh filter-lists-custom）
"""
import json
import pathlib
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []

PAGE = """<!doctype html><html><head><meta charset="utf-8"><title>Filter Fixture</title></head><body>
<div class="ad-box">AD</div>
<div class="local-ad">LOCAL</div>
<img id="pic" src="/blocked.png" onerror="window.__blocked=1" onload="window.__blocked=0">
</body></html>"""

RULES = """! custom URL rules
##.ad-box
||127.0.0.1/blocked.png$image
"""

LOCAL_RULES = """! local rules
##.local-ad
"""


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):  # noqa: N802
        path = urllib.parse.urlparse(self.path).path
        if path == "/rules.txt":
            body, ctype = RULES, "text/plain; charset=utf-8"
        elif path == "/html.txt":
            body, ctype = "<!doctype html><html><body>not a list</body></html>", "text/html; charset=utf-8"
        elif path == "/blocked.png":
            body, ctype = b"not-an-image", "image/png"
        else:
            body, ctype = PAGE, "text/html; charset=utf-8"
        data = body.encode() if isinstance(body, str) else body
        self.send_response(200)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=70):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def filters():
    return call("GET", "/filters").get("lists") or []


def row(fid):
    return next((r for r in filters() if r.get("id") == fid), None)


def execute(js):
    return call("POST", "/execute", {"js": js}).get("result")


def navigate(url):
    call("POST", "/new-tab", {"url": url})
    deadline = time.time() + 15
    while time.time() < deadline:
        tabs = call("GET", "/state").get("tabs") or []
        for index, tab in enumerate(tabs):
            if url in (tab.get("url") or ""):
                call("POST", "/switch-tab", {"index": index})
                ready = execute("document.readyState === 'complete' && !!document.querySelector('.ad-box')")
                if ready is True:
                    return True
        time.sleep(0.25)
    return False


def reload_page():
    call("POST", "/reload", {})
    time.sleep(0.8)


def page_state():
    raw = execute("JSON.stringify({ad:getComputedStyle(document.querySelector('.ad-box')).display,"
                  "local:getComputedStyle(document.querySelector('.local-ad')).display,"
                  "blocked:window.__blocked||0})")
    try:
        return json.loads(raw or "{}")
    except Exception:
        return {}


def wait_state(pred, timeout=8):
    deadline = time.time() + timeout
    last = {}
    while time.time() < deadline:
        last = page_state()
        if pred(last):
            return last
        time.sleep(0.25)
    return last


def wait_list(fid, pred, timeout=10):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        last = row(fid)
        if last is not None and pred(last):
            return last
        time.sleep(0.2)
    return last or {}


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-filters-"))
    local_file = folder / "local-rules.txt"
    local_file.write_text(LOCAL_RULES)
    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    base = f"http://127.0.0.1:{server.server_address[1]}"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    created = []
    try:
        initial = filters()
        builtin_ids = {r.get("id") for r in initial}
        ok("初始筛选列表包含 4 张内置列表",
           {"easylist-china", "easylist", "adguard-annoyances", "ublock-quick-fixes"} <= builtin_ids
           and all(not r.get("custom") for r in initial), initial)

        bads = [
            call("POST", "/filters/custom", {"url": "file:///tmp/x.txt"}),
            call("POST", "/filters/custom", {"url": "https://example.com/" + "a" * 2100}),
            call("POST", "/filters/custom", {"name": "   ", "url": f"{base}/rules.txt"}),
            call("POST", "/filters/custom", {"abp": "<!doctype html><p>x"}),
            call("POST", "/filters/custom", {"path": str(folder / "missing.txt")}),
            call("POST", "/filters/custom", {"url": f"{base}/rules.txt", "abp": "##.x"}),
        ]
        ok("非法 URL/名称/HTML/缺文件/多来源均被拒且列表不变",
           all(r.get("ok") is False and r.get("error") for r in bads)
           and len(filters()) == len(initial), [r.get("error") for r in bads])

        added = call("POST", "/filters/custom", {"name": "Company Rules", "url": f"{base}/rules.txt"})
        url_id = added.get("id") or ""
        ok("从 URL 添加自定义列表并编译成功",
           added.get("ok") is True and added.get("compiled") is True
           and added.get("kind") == "url" and added.get("ruleCount", 0) > 0,
           added)
        if url_id:
            created.append(url_id)
        got = wait_list(url_id, lambda r: r.get("custom") is True and r.get("ruleCount", 0) > 0)
        ok("/filters 行带 custom/kind/source",
           got.get("custom") is True and got.get("kind") == "url"
           and got.get("enabled") is True and str(got.get("source", "")).endswith("/rules.txt"), got)

        ok("fixture 页面就绪", navigate(f"{base}/page"))
        hidden = wait_state(lambda s: s.get("ad") == "none" and s.get("blocked") == 1
                            and s.get("local") != "none")
        ok("URL 自定义规则在页面生效（.ad-box 隐藏 + blocked.png 被拦截）",
           hidden.get("ad") == "none" and hidden.get("blocked") == 1
           and hidden.get("local") != "none", hidden)

        toggled = call("POST", "/filters/toggle", {"id": url_id, "enabled": False})
        reload_page()
        shown = wait_state(lambda s: s.get("ad") != "none")
        ok("关闭自定义列表后刷新页面规则撤销",
           toggled.get("ok") is True and shown.get("ad") != "none", (toggled, shown))
        call("POST", "/filters/toggle", {"id": url_id, "enabled": True})
        reload_page()
        again = wait_state(lambda s: s.get("ad") == "none")
        ok("重新开启后规则恢复", again.get("ad") == "none", again)

        local_added = call("POST", "/filters/custom",
                           {"name": "Local Rules", "path": str(local_file)})
        local_id = local_added.get("id") or ""
        ok("本地文件导入成功且 kind=local",
           local_added.get("ok") is True and local_added.get("compiled") is True
           and local_added.get("kind") == "local", local_added)
        if local_id:
            created.append(local_id)
        wait_list(local_id, lambda r: r.get("custom") is True and r.get("kind") == "local")
        reload_page()
        local_hidden = wait_state(lambda s: s.get("local") == "none")
        ok("本地规则在页面生效（.local-ad 隐藏）", local_hidden.get("local") == "none", local_hidden)

        call("GET", "/filters/refresh?id=" + local_id)
        refreshed = wait_list(local_id, lambda r: r.get("updating") is False and r.get("ruleCount", 0) > 0)
        ok("本地列表可强制重编译且无需网络", refreshed.get("ruleCount", 0) > 0, refreshed)

        bad_compile = call("POST", "/filters/custom",
                           {"name": "HTML list", "url": f"{base}/html.txt"})
        bad_id = bad_compile.get("id") or ""
        ok("编译失败保留自定义定义并回报 error",
           bad_compile.get("ok") is True and bad_compile.get("compiled") is False
           and bool(bad_compile.get("error")), bad_compile)
        if bad_id:
            created.append(bad_id)
        bad_row = wait_list(bad_id, lambda r: r.get("updating") is False)
        ok("坏列表行可见且带 error",
           bad_row.get("custom") is True and bool(bad_row.get("error")), bad_row)

        ok("删除自定义 URL 列表", call("POST", "/filters/custom/remove", {"id": url_id}).get("ok") is True)
        created.remove(url_id)
        reload_page()
        after_delete = wait_state(lambda s: s.get("ad") != "none")
        ok("删除后行消失且规则不再生效",
           row(url_id) is None and after_delete.get("ad") != "none", after_delete)
        builtin_remove = call("POST", "/filters/custom/remove", {"id": "easylist-china"})
        ok("内置列表不能被 custom/remove 删除",
           builtin_remove.get("ok") is False and row("easylist-china") is not None, builtin_remove)
        still_builtin = {r.get("id") for r in filters()}
        ok("内置列表仍在", {"easylist-china", "easylist", "adguard-annoyances", "ublock-quick-fixes"} <= still_builtin)

        shot = call("GET", "/panel/snapshot?name=filterlists", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("filterlists 离屏快照拍得出来",
           shot_path.is_file() and shot_path.stat().st_size > 1000
           and shot.get("custom") == 2,
           json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))
    finally:
        for fid in list(created):
            try:
                call("POST", "/filters/custom/remove", {"id": fid})
            except Exception:
                pass
        try:
            server.shutdown()
        except Exception:
            pass
    failed = [label for label, good in checks if not good]
    print(f"\n自定义过滤列表 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
