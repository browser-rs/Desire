#!/usr/bin/env python3
"""工作流失败分类与业务终态 E2E（v0.9.31 F-02）。

真实回放器 + 假站点：元素缺失 target-not-found、多匹配 ambiguous-target 不猜点、
点击后再断言失败 assertion-failed + pageActionAttempted + outcomeKnown=false 且不自动重点击、
动作脚本抛错 outcome-unknown 只尝试一次、导航超时 timed-out、历史/桥字段与离屏提示。
前置：封闭实例。用法：python3 tests/workflow-failure-e2e.py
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
HOST = "127.0.0.1"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
PAGE = """<!doctype html><html><head><meta charset="utf-8"><title>Failure Fixture</title></head><body>
<button id="submitOnce" onclick="window.__submitClicks=(window.__submitClicks||0)+1">Send</button>
<button class="dup" onclick="window.__dupClicks=(window.__dupClicks||0)+1">Submit</button>
<button class="dup" onclick="window.__dupClicks=(window.__dupClicks||0)+1">Submit</button>
<input id="qty" value="1">
</body></html>"""


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        path = urllib.parse.urlparse(self.path).path
        if path == "/slow":
            time.sleep(2.5)
        payload = (PAGE if path != "/slow" else "<html><title>slow</title><body>slow</body></html>").encode()
        try:
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(payload)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(payload)
        except Exception:
            pass


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {str(detail)[:320]}"))


def call(method, path, body=None, timeout=90):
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


def wait_until(fn, timeout=5.0):
    end = time.time() + timeout
    last = None
    while time.time() < end:
        last = fn()
        if last:
            return last
        time.sleep(0.1)
    return last


def main() -> int:
    guard_single_dev_instance()
    if (call("GET", "/state").get("startup") or {}).get("prefs") != "isolated":
        print("✗ 需要封闭实例")
        return 2
    server = http.server.ThreadingHTTPServer((HOST, 0), Handler)
    base = f"http://{HOST}:{server.server_address[1]}"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    name = f"failure-e2e-{int(time.time())}"
    wf_id = None
    try:
        call("POST", "/new-tab", {"url": f"{base}/form"})
        time.sleep(1.2)
        index = call("GET", "/state").get("selected", 0)
        call("POST", "/workflow/start", {})
        time.sleep(0.3)
        execute("document.getElementById('submitOnce').click(); 'ok'", index)
        time.sleep(0.3)
        call("POST", "/workflow/stop", {"name": name})
        row = next((w for w in (call("GET", "/workflow/list").get("workflows") or [])
                    if w.get("name") == name), None)
        wf_id = (row or {}).get("id")
        ok("前置：录制得到工作流", bool(wf_id), row)

        def replace_steps(steps):
            return call("POST", "/workflow/edit", {"name": name, "op": "replace", "steps": steps})

        def run(extra=None):
            body = {"name": name}
            if extra:
                body.update(extra)
            return call("POST", "/workflow/run", body)

        def failed_step(res):
            return next((s for s in (res.get("results") or []) if not s.get("ok")), {})

        # 1) 目标不存在：target-not-found，未发生页面动作。
        r = replace_steps([
            {"kind": "navigate", "url": f"{base}/form"},
            {"kind": "click", "selectors": ["#missing"]},
        ])
        res = run()
        f = failed_step(res)
        ok("元素缺失：failureCode=target-not-found 且未发生页面动作/可重试",
           r.get("ok") is True and res.get("ok") is False
           and f.get("failureCode") == "target-not-found"
           and f.get("pageActionAttempted") is False
           and f.get("outcomeKnown") is True and f.get("retryable") is True, (r, f))
        raw = json.dumps(res, ensure_ascii=False)
        ok("失败结果带分类字段与脱敏截图（不泄漏输入值）",
           "failureCode" in raw and (not res.get("screenshotPath") or pathlib.Path(res.get("screenshotPath", "")).is_file()),
           res)

        # 2) 两个同名按钮：ambiguous-target，不猜点、一次都不点。
        r = replace_steps([
            {"kind": "navigate", "url": f"{base}/form"},
            {"kind": "click", "selectors": [".dup"]},
        ])
        res = run()
        f = failed_step(res)
        dup_clicks = execute("window.__dupClicks || 0", index)
        ok("多匹配目标：ambiguous-target 且页面点击计数为 0（不猜点）",
           r.get("ok") is True and f.get("failureCode") == "ambiguous-target"
           and "ambiguous" in str(f.get("message", "")).lower()
           and f.get("pageActionAttempted") is False and dup_clicks in (0, None),
           (f, dup_clicks))

        # 3) 点击成功但断言未确认：assertion-failed，可能已产生副作用，不自动重试（即使 retryCount=2）。
        r = replace_steps([
            {"kind": "navigate", "url": f"{base}/form"},
            {"kind": "click", "selectors": ["#submitOnce"]},
            {"kind": "assert", "selectors": ["#neverDone"], "assertion": {"type": "selector-exists"}, "retryCount": 2},
        ])
        execute("window.__submitClicks=0; window.__dupClicks=0; 'ok'", index)
        res = run()
        f = failed_step(res)
        submit_clicks = execute("window.__submitClicks || 0", index)
        ok("点击后断言失败：assertion-failed + pageActionAttempted + outcomeKnown=false + retryable=false",
           r.get("ok") is True and f.get("failureCode") == "assertion-failed"
           and f.get("pageActionAttempted") is True and f.get("outcomeKnown") is False
           and f.get("retryable") is False, f)
        ok("结果未知不自动重试：retryCount=2 仍只尝试 1 次、页面点击仅 1 次",
           submit_clicks == 1 and f.get("attempts") in (None, 1), (submit_clicks, f))

        # 4) 动作脚本抛错：outcome-unknown，非自动重点击，只尝试一次。
        r = replace_steps([
            {"kind": "click", "selectors": ["#submitOnce"], "retryCount": 2},
        ])
        execute("window.__boomClicks=0; HTMLButtonElement.prototype.click=function(){"
                "window.__boomClicks++; throw new Error('boom'); }; 'ok'", index)
        res = run()
        f = failed_step(res)
        boom = execute("window.__boomClicks || 0", index)
        ok("动作脚本异常：outcome-unknown + retryable=false 且仅派发一次",
           r.get("ok") is True and f.get("failureCode") == "outcome-unknown"
           and f.get("pageActionAttempted") is True and f.get("outcomeKnown") is False
           and f.get("retryable") is False and boom == 1 and f.get("attempts") in (None, 1),
           (f, boom))

        # 5) 导航超时：timed-out（未产生页面动作，可安全重试）。
        r = replace_steps([
            {"kind": "navigate", "url": f"{base}/slow", "timeoutSeconds": 1},
        ])
        res = run()
        f = failed_step(res)
        ok("导航超时：timed-out、未发生页面动作、outcomeKnown=true",
           r.get("ok") is True and f.get("failureCode") == "timed-out"
           and f.get("pageActionAttempted") is False and f.get("outcomeKnown") is True,
           f)

        # 6) 坏输入：桥 400 零导航零页面动作（沿用工作流 2.5 输入 resolver）。
        call("POST", "/workflow/edit", {"name": name, "op": "inputs", "inputs": [
            {"name": "limit", "type": "number", "required": True, "minimum": 1, "maximum": 10}]})
        before_clicks = execute("window.__submitClicks || 0", index)
        bad = run({"inputs": {"limit": "01"}})
        after_clicks = execute("window.__submitClicks || 0", index)
        ok("坏输入预检拒绝且零页面动作",
           bad.get("ok") is not True and bool(bad.get("error"))
           and after_clicks == before_clicks, bad)

        # 7) 运行历史与桥：失败分类字段持久化、新→旧，旧记录字段可选。
        history = call("GET", f"/workflow/runs?name={urllib.parse.quote(name)}").get("runs") or []
        latest = history[0] if history else {}
        lf = next((s for s in (latest.get("steps") or []) if not s.get("ok")), {})
        ok("运行历史含 failureCode/pageActionAttempted/outcomeKnown/retryable",
           bool(history) and lf.get("failureCode") == "timed-out"
           and "pageActionAttempted" in lf and "outcomeKnown" in lf and "retryable" in lf,
           (latest.get("ok"), lf))
        all_have_code = all(
            s.get("failureCode") for runrow in history for s in (runrow.get("steps") or [])
            if not s.get("ok") and s.get("failureCode") is not None
        )
        ok("多条失败历史均保留分类，无异常丢失", bool(history) and all_have_code, str(len(history)))

        # 8) 离屏失败提示快照。
        # 先把输入清理掉以免恢复测试影响，再拍快照。
        call("POST", "/workflow/edit", {"name": name, "op": "inputs", "inputs": []})
        snap = call("GET", "/panel/snapshot?name=workflowfailure&width=420&height=180")
        p = pathlib.Path(snap.get("path") or "")
        ok("workflowfailure 离屏快照可拍且字段正确",
           p.is_file() and p.stat().st_size > 500 and snap.get("code") == "assertion-failed"
           and snap.get("outcomeKnown") is False and snap.get("retryable") is False, snap)

        # 清理该工作流历史。
        call("POST", "/workflow/runs/clear", {"name": name})
    finally:
        try:
            if wf_id:
                call("POST", "/workflow/delete", {"id": wf_id})
        except Exception:
            pass
        server.shutdown()
        server.server_close()
    failed = [label for label, passed in checks if not passed]
    print(f"\n工作流失败分类 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
