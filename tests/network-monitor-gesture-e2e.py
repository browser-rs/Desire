#!/usr/bin/env python3
r"""网络监控手势修复 E2E（v0.9.22 ⑧-1）：读完响应体再 window.open 不再被拦。

旧实现 `response.clone().text()` 把响应体分流，页面自己的 text()/json() 在手势之外
resolve——"fetch → 读 JSON → window.open / share / fullscreen / play"被当成无手势
动作拦掉。现在改成包住 Response 实例的四个读法；没人读的响应标记 `_bodyUnread`。

前置：封闭实例（run-targeted 起）。
用法：python3 tests/network-monitor-gesture-e2e.py
"""

import http.server
import json
import pathlib
import sys
import threading
import time
import urllib.parse
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
HOST = "127.0.0.1"
checks = []

PAGE = """<!doctype html><html><head><meta charset="utf-8"><title>netfix</title></head><body>
<button id="go">go</button>
<script>
window.__openResult = 'unset';
window.__bodyText = '';
document.getElementById('go').addEventListener('click', function () {
  fetch('/api/data').then(function (r) { return r.text(); }).then(function (t) {
    window.__bodyText = t;
    window.__openResult = window.open('/popup', '_blank', 'width=500,height=600');
  });
});
</script></body></html>"""


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        path = urllib.parse.urlparse(self.path).path
        if path == "/api/data":
            body = '{"marker":"NETFIX-BODY"}'
            ctype = "application/json"
            extra = {}
        elif path == "/api/unread":
            body = '{"marker":"NETFIX-UNREAD"}'
            ctype = "application/json"
            extra = {}
        elif path == "/popup":
            body = "<!doctype html><title>popup</title><div>popup</div>"
            ctype = "text/html; charset=utf-8"
            extra = {}
        else:
            body = PAGE
            ctype = "text/html; charset=utf-8"
            extra = {"Cache-Control": "no-store"}
        payload = body.encode()
        self.send_response(200)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(payload)))
        for key, value in extra.items():
            self.send_header(key, value)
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


def har():
    raw = urllib.request.urlopen(
        urllib.request.Request(BASE + "/devtools/har?scope=all"), timeout=30).read().decode()
    return json.loads(raw)


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2

    server = http.server.ThreadingHTTPServer((HOST, 0), Handler)
    base = f"http://{HOST}:{server.server_address[1]}"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        call("POST", "/settings/popup-block", {"enabled": True})
        call("POST", "/new-tab", {"url": f"{base}/page"})
        time.sleep(1.6)
        index = call("GET", "/state").get("selected", 0)

        execute("document.getElementById('go').click(); 'clicked'", index)
        time.sleep(1.5)
        opened = execute("window.__openResult === null ? 'blocked' : "
                         "(window.__openResult === 'unset' ? 'unset' : 'opened')", index)
        body = execute("window.__bodyText", index)
        ok("读完响应体后 window.open 仍带手势（不再被拦）", opened == "opened", opened)
        ok("页面确实读到了响应体", "NETFIX-BODY" in (body or ""), (body or "")[:80])

        # 手势 window.open 走真弹窗窗口（OAuth 形态），不是标签页：用 /windows 看。
        windows = call("GET", "/windows").get("windows") or []
        popup = next((w for w in windows
                      if "popup" in (w.get("title") or "").lower()), None)
        ok("弹窗窗口真的开了（/windows 里有 popup）", popup is not None, windows)

        records = har().get("log", {}).get("entries", [])
        data_entry = next((e for e in records
                           if "/api/data" in (e.get("request", {}).get("url") or "")), None)
        ok("网络日志仍记到了响应体",
           data_entry is not None
           and "NETFIX-BODY" in ((data_entry.get("response", {}).get("content") or {}).get("text") or ""),
           json.dumps(data_entry, ensure_ascii=False)[:200] if data_entry else "no entry")

        execute("fetch('/api/unread'); 'sent'", index)
        time.sleep(0.8)
        records = har().get("log", {}).get("entries", [])
        unread_entry = next((e for e in records
                             if "/api/unread" in (e.get("request", {}).get("url") or "")), None)
        ok("没人读的响应标记 _bodyUnread",
           unread_entry is not None and unread_entry.get("_bodyUnread") is True,
           json.dumps(unread_entry or {}, ensure_ascii=False)[:200])
    finally:
        call("POST", "/settings/popup-block", {"enabled": False})
        server.shutdown()

    failed = [label for label, good in checks if not good]
    print(f"\n网络监控手势 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  -", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
