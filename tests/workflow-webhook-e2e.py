#!/usr/bin/env python3
r"""工作流 2.4 Webhook 触发 E2E（v0.9.29 ③-1）。

工作流输入 + 断言 → 启用 webhook 得到本地 URL → POST JSON 202 异步离屏执行 →
运行历史 trigger=webhook 且不含输入值 → 400/404/405/413/429/422 边界 →
敏感输入/跨标签启用拒绝与编辑后自动降级 → 轮换/停用/删除 → workflowwebhook 快照。

前置：封闭实例（run-targeted 起）。不占前台。
用法：python3 tests/workflow-webhook-e2e.py（bash tests/run-targeted.sh workflow-webhook）
"""
import http.client
import http.server
import json
import pathlib
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
HOST = "127.0.0.1"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
NAME = ""

MAIN = """<!doctype html><html><head><meta charset="utf-8"><title>Webhook Main</title></head><body>
<input id="out"><input id="flag">
</body></html>"""

SLOW = """<!doctype html><html><head><meta charset="utf-8"><title>Slow</title></head><body>
<input id="out">
<div id="ready">waiting</div>
<script>
setTimeout(function () {
  var d = document.createElement('div');
  d.id = 'slow';
  d.textContent = 'ready';
  document.body.appendChild(d);
}, 1800);
</script>
</body></html>"""


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        path = urllib.parse.urlparse(self.path).path
        body = SLOW if path == "/slow" else MAIN
        payload = body.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(payload)


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def post_hook(url, body=None, raw=None):
    data = raw if raw is not None else json.dumps(body if body is not None else {}).encode()
    req = urllib.request.Request(url, data=data, method="POST",
                                 headers={"Content-Type": "application/json"})
    try:
        with opener.open(req, timeout=10) as resp:
            return resp.status, json.loads(resp.read().decode() or "{}")
    except urllib.error.HTTPError as exc:
        raw_body = exc.read().decode()
        try:
            return exc.code, json.loads(raw_body or "{}")
        except Exception:
            return exc.code, {"raw": raw_body[:120]}
    except urllib.error.URLError:
        # 无其他启用的 webhook 时监听器会停掉——旧 URL 连接被拒同样表示已失效。
        return 0, {"connection": "refused"}


def post_hook_raw(url, method="POST", headers=None, content_length=None):
    parsed = urllib.parse.urlparse(url)
    conn = http.client.HTTPConnection(parsed.hostname, parsed.port, timeout=10)
    conn.putrequest(method, parsed.path)
    if content_length is not None:
        conn.putheader("Content-Length", str(content_length))
    for k, v in (headers or {}).items():
        conn.putheader(k, v)
    conn.endheaders()
    resp = conn.getresponse()
    status = resp.status
    resp.read()
    conn.close()
    return status


def workflow():
    rows = call("GET", "/workflow/list").get("workflows") or []
    return next((r for r in rows if r.get("name") == NAME), None)


def edit(body):
    return call("POST", "/workflow/edit", {"id": WORKFLOW_ID, **body})


def step(kind, **extra):
    row = {"kind": kind, "selectors": [], "sensitive": False}
    row.update(extra)
    return row


def set_steps(steps):
    return edit({"op": "replace", "steps": steps})


def set_inputs(rows):
    return edit({"op": "inputs", "inputs": rows})


def runs():
    return call("GET", f"/workflow/runs?id={WORKFLOW_ID}").get("runs") or []


def wait_run(pred, timeout=15):
    deadline = time.time() + timeout
    last = []
    while time.time() < deadline:
        last = runs()
        if pred(last):
            return last
        time.sleep(0.25)
    return last


def wait_url(workflow_id):
    deadline = time.time() + 5
    last = {}
    while time.time() < deadline:
        last = call("GET", f"/workflow/webhook?id={workflow_id}")
        if last.get("url"):
            return last
        time.sleep(0.15)
    return last


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    global NAME, WORKFLOW_ID
    NAME = f"webhook-e2e-{int(time.time())}"
    server = http.server.ThreadingHTTPServer((HOST, 0), Handler)
    base = f"http://{HOST}:{server.server_address[1]}"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    WORKFLOW_ID = ""
    try:
        tpl = call("POST", "/workflow/template", {"template": "load-more", "url": f"{base}/main"})
        row = tpl.get("workflow") or {}
        WORKFLOW_ID = row.get("id") or ""
        NAME = row.get("name") or NAME
        ok("创建基础工作流", bool(WORKFLOW_ID), tpl)

        flow = [
            step("navigate", url=f"{base}/main"),
            step("input", selectors=["#out"], value="{{order}}"),
            step("input", selectors=["#flag"], value="{{flag}}"),
            step("assert", selectors=["#out"],
                 assertion={"type": "value-equals", "expected": "{{order}}"}),
            step("assert", selectors=["#flag"],
                 assertion={"type": "value-equals", "expected": "{{flag}}"}),
        ]
        ok("写入步骤", set_steps(flow).get("ok") is True)
        ok("声明输入 order(required)/flag",
           set_inputs([{"name": "order", "required": True}, {"name": "flag"}]).get("ok") is True)

        before = workflow() or {}
        ok("初始 webhook 未启用且 eligible",
           before.get("webhookEnabled") is False and before.get("webhookEligible") is True
           and "webhookBlockedReason" not in before, before)

        enabled = call("POST", "/workflow/webhook", {"id": WORKFLOW_ID, "enabled": True})
        url = enabled.get("url") or wait_url(WORKFLOW_ID).get("url") or ""
        ok("启用 webhook 返回本地 URL",
           enabled.get("ok") is True and enabled.get("enabled") is True
           and url.startswith("http://127.0.0.1:") and "/workflow-hook/" in url, enabled)

        status, body = post_hook(url, {"order": "ORD-29-SECRET", "flag": True})
        ok("合法 POST 返回 202 accepted",
           status == 202 and body.get("ok") is True and body.get("accepted") is True
           and body.get("workflowID") == WORKFLOW_ID, (status, body))
        got = wait_run(lambda rs: any(r.get("trigger") == "webhook" for r in rs))
        wh_runs = [r for r in got if r.get("trigger") == "webhook"]
        latest = wh_runs[0] if wh_runs else {}
        ok("运行历史写入 trigger=webhook 且成功（5 步，input 值生效）",
           latest.get("ok") is True and latest.get("workflowID") == WORKFLOW_ID
           and len(latest.get("steps") or []) == 5, latest)
        raw_run = json.dumps(latest, ensure_ascii=False)
        ok("运行记录不含输入值", "ORD-29-SECRET" not in raw_run, raw_run[:240])

        # 输入值边界：空 body 缺 required / 未知键 / null / 对象 / JSON 非对象 / 超大
        status, body = post_hook(url, raw=b"")
        ok("空 body 缺 required 返回 400",
           status == 400 and "missing required input: order" in str(body.get("error")), (status, body))
        status, body = post_hook(url, {"order": "A", "nope": 1})
        ok("未知输入键返回 400",
           status == 400 and "unknown input: nope" in str(body.get("error")), (status, body))
        status, body = post_hook(url, {"order": {"a": 1}})
        ok("对象输入值返回 400",
           status == 400 and "unsupported value" in str(body.get("error")), (status, body))
        status, body = post_hook(url, raw=b"[1,2]")
        ok("非对象 JSON 返回 400",
           status == 400 and "JSON object" in str(body.get("error")), (status, body))
        status = post_hook_raw(url, method="GET")
        ok("GET 方法返回 405", status == 405, status)
        status = post_hook_raw(url, method="POST", headers={"Content-Type": "application/json"},
                               content_length=16385)
        ok("Content-Length 超过 16KB 返回 413", status == 413, status)
        bad_url = url[:-1] + ("0" if url[-1] != "0" else "1")
        status, body = post_hook(bad_url, {"order": "A"})
        ok("未知 token 返回 404", status == 404, (status, body))

        # 敏感输入：编辑后自动降级；启用被拒；恢复后可重新启用
        ok("添加敏感输入（保存后自动关闭 webhook）",
           set_inputs([{"name": "order", "required": True}, {"name": "flag"},
                       {"name": "secret", "sensitive": True}]).get("ok") is True)
        after = workflow() or {}
        ok("编辑后 summary webhookEnabled=false 且 blocked 原因可见",
           after.get("webhookEnabled") is False and after.get("webhookEligible") is False
           and "sensitive inputs" in str(after.get("webhookBlockedReason")), after)
        rejected = call("POST", "/workflow/webhook", {"id": WORKFLOW_ID, "enabled": True})
        ok("敏感输入启用 webhook 被拒",
           rejected.get("ok") is False and "sensitive inputs" in str(rejected.get("error")), rejected)
        status, body = post_hook(url, {"order": "A"})
        ok("自动降级后旧 URL 失效（404 或监听停止连接拒绝）",
           status in (404, 0), (status, body))

        ok("恢复非敏感输入", set_inputs([{"name": "order", "required": True}, {"name": "flag"}]).get("ok") is True)
        # 跨标签步骤：启用被拒
        ok("写入含 openTab 的步骤", set_steps(flow + [step("openTab", url=f"{base}/main")]).get("ok") is True)
        rejected = call("POST", "/workflow/webhook", {"id": WORKFLOW_ID, "enabled": True})
        ok("跨标签步骤启用 webhook 被拒",
           rejected.get("ok") is False and "open or switch tabs" in str(rejected.get("error")), rejected)
        ok("恢复普通步骤", set_steps(flow).get("ok") is True)

        # 重新启用 → 轮换 token → 旧 URL 失效、新 URL 可用
        enabled2 = call("POST", "/workflow/webhook", {"id": WORKFLOW_ID, "enabled": True})
        url1 = enabled2.get("url") or wait_url(WORKFLOW_ID).get("url") or ""
        rotated = call("POST", "/workflow/webhook", {"id": WORKFLOW_ID, "rotate": True})
        url2 = rotated.get("url") or wait_url(WORKFLOW_ID).get("url") or ""
        ok("轮换返回新 URL 且与旧不同",
           rotated.get("ok") is True and bool(url1) and bool(url2) and url1 != url2,
           (url1, url2))
        status, body = post_hook(url1, {"order": "OLD"})
        ok("轮换后旧 URL 404", status == 404, (status, body))
        ids_before_new = {r.get("id") for r in runs()}
        status, body = post_hook(url2, {"order": "NEW", "flag": False})
        ok("轮换后新 URL 202", status == 202, (status, body))
        wait_run(lambda rs: any(
            r.get("id") not in ids_before_new and r.get("trigger") == "webhook"
            and r.get("ok") is True and len(r.get("steps") or []) == 5 for r in rs))
        time.sleep(0.3)

        # 单飞并发：waitFor 步骤保持 1.8s，第二次 POST 立即 429
        slow_flow = [
            step("navigate", url=f"{base}/slow"),
            step("waitFor", selectors=["#slow"], timeoutSeconds=10),
            step("input", selectors=["#out"], value="{{order}}"),
            step("assert", selectors=["#out"],
                 assertion={"type": "value-equals", "expected": "{{order}}"}),
        ]
        ok("写入 slow 步骤", set_steps(slow_flow).get("ok") is True)
        # 重新启用（编辑保存会自动关闭 webhook，因当前仍合法且步骤仍合法 -> 实际上仍 enabled；保险起见显式启用）
        current = call("GET", f"/workflow/webhook?id={WORKFLOW_ID}")
        if not current.get("url"):
            call("POST", "/workflow/webhook", {"id": WORKFLOW_ID, "enabled": True})
            url2 = wait_url(WORKFLOW_ID).get("url") or url2
        else:
            url2 = current.get("url") or url2
        slow_before = {r.get("id") for r in runs()}
        first_status, first_body = post_hook(url2, {"order": "BUSY-1"})
        second_status, second_body = post_hook(url2, {"order": "BUSY-2"})
        ok("同一工作流并发触发：第二个请求 429 workflow busy",
           first_status == 202 and second_status == 429
           and second_body.get("error") == "workflow busy",
           (first_status, second_status, second_body))
        done = wait_run(lambda rs: any(
            r.get("id") not in slow_before and r.get("trigger") == "webhook"
            and r.get("ok") is True and len(r.get("steps") or []) == 4 for r in rs), timeout=20)
        ok("并发首请求最终完成且成功",
           any(r.get("id") not in slow_before and r.get("trigger") == "webhook"
               and r.get("ok") is True and len(r.get("steps") or []) == 4 for r in done),
           done[:1])

        # 停用
        disabled = call("POST", "/workflow/webhook", {"id": WORKFLOW_ID, "enabled": False})
        status, body = post_hook(url2, {"order": "AFTER"})
        ok("停用后 POST 失效（404 或监听停止连接拒绝）",
           disabled.get("ok") is True and disabled.get("enabled") is False
           and status in (404, 0), (disabled, status, body))

        shot = call("GET", "/panel/snapshot?name=workflowwebhook", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("workflowwebhook 离屏快照拍得出来",
           shot_path.is_file() and shot_path.stat().st_size > 1000
           and shot.get("enabled") is True,
           json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))
    finally:
        try:
            if WORKFLOW_ID:
                call("POST", "/workflow/delete", {"id": WORKFLOW_ID})
            call("POST", "/workflow/runs/clear", {})
        except Exception:
            pass
        try:
            server.shutdown()
        except Exception:
            pass
    failed = [label for label, good in checks if not good]
    print(f"\n工作流 Webhook E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
