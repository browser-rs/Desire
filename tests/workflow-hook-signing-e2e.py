#!/usr/bin/env python3
r"""工作流 Webhook 签名、防重放与轮换 E2E（v0.9.30 ④-1）。

桥启用默认时间戳签名（生成密钥只回显一次）→ set 已知密钥/旧密钥失效 →
合法时间戳请求 202 并运行 → 缺时间戳/非法/过期/未来/缺签名/错签名均 401
通用体且不执行、不回显值 → 错签名不占重放缓存 → 重复重放 401 且不执行 →
轮换宽限内旧/新密钥均有效、retire 立即失效、零宽限旧密钥立即失效 →
requireTimestamp 关闭/恢复 → 忙时 429 Retry-After 且同一请求重试成功（429
不消费重放）→ 备份导出剥离 token/secretRef/密钥、导入关闭监听并重签才能
启用 → workflowwebhook 离屏快照。

前置：封闭实例（run-targeted 起）。不占前台。
用法：python3 tests/workflow-hook-signing-e2e.py（bash tests/run-targeted.sh workflow-hook-signing）
"""
import base64
import hashlib
import hmac
import http.client
import http.server
import json
import pathlib
import sys
import tempfile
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
WORKFLOW_ID = ""
SECRET_A = "a" * 64
SECRET_B = "b" * 64
SECRET_C = "c" * 64
SECRET_D = "d" * 64

MAIN = """<!doctype html><html><head><meta charset="utf-8"><title>Signed Main</title></head><body>
<input id="out">
<div id="marker">main</div>
</body></html>"""

SLOW = """<!doctype html><html><head><meta charset="utf-8"><title>Signed Slow</title></head><body>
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


def call_raw(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            return resp.read().decode()
    except urllib.error.HTTPError as exc:
        return exc.read().decode()


def send_http(url, raw, headers, method="POST"):
    parsed = urllib.parse.urlparse(url)
    conn = http.client.HTTPConnection(parsed.hostname, parsed.port, timeout=15)
    try:
        conn.request(method, parsed.path, body=raw, headers=headers)
        resp = conn.getresponse()
        status = resp.status
        hdrs = {k.lower(): v for k, v in resp.getheaders()}
        text = resp.read().decode()
        try:
            parsed_body = json.loads(text) if text else {}
        except Exception:
            parsed_body = {"raw": text[:160]}
        return status, parsed_body, hdrs
    except (ConnectionError, OSError):
        return 0, {"connection": "refused"}, {}
    finally:
        conn.close()


def signed_headers(secret, raw, ts=None, sign_timestamp=True, include_timestamp=True,
                   include_signature=True, signature_override=None, timestamp_header=None):
    ts = int(time.time()) if ts is None else ts
    payload = f"{ts}.".encode() + raw if sign_timestamp else raw
    sig = "sha256=" + hmac.new(secret.encode(), payload, hashlib.sha256).hexdigest()
    headers = {"Content-Type": "application/json"}
    if include_timestamp:
        headers["X-Desire-Timestamp"] = str(ts) if timestamp_header is None else timestamp_header
    if include_signature:
        headers["X-Desire-Signature-256"] = sig if signature_override is None else signature_override
    return headers, ts, sig


def post_signed(url, raw, secret, **kwargs):
    headers, ts, sig = signed_headers(secret, raw, **kwargs)
    status, body, hdrs = send_http(url, raw, headers)
    return status, body, hdrs, headers, ts, sig


def workflow():
    rows = call("GET", "/workflow/list").get("workflows") or []
    return next((r for r in rows if r.get("name") == NAME), None)


def edit(body):
    return call("POST", "/workflow/edit", {"id": WORKFLOW_ID, **body})


def set_steps(steps):
    return edit({"op": "replace", "steps": steps})


def set_inputs(rows):
    return edit({"op": "inputs", "inputs": rows})


def step(kind, **extra):
    row = {"kind": kind, "selectors": [], "sensitive": False}
    row.update(extra)
    return row


def status():
    return call("GET", f"/workflow/webhook?id={urllib.parse.quote(WORKFLOW_ID)}")


def action(name, **extra):
    return call("POST", "/workflow/webhook", {"id": WORKFLOW_ID, "action": name, **extra})


def runs():
    return call("GET", f"/workflow/runs?id={urllib.parse.quote(WORKFLOW_ID)}").get("runs") or []


def wait_new_run(before, timeout=20):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if any(r.get("id") not in before and r.get("trigger") == "webhook"
               and r.get("ok") is True for r in runs()):
            return True
        time.sleep(0.2)
    return False


def wait_ok_count(target, timeout=20):
    deadline = time.time() + timeout
    last = []
    while time.time() < deadline:
        last = [r for r in runs() if r.get("trigger") == "webhook" and r.get("ok") is True]
        if len(last) >= target:
            return last
        time.sleep(0.25)
    return last


def wait_run(predicate, timeout=15):
    deadline = time.time() + timeout
    last = []
    while time.time() < deadline:
        last = runs()
        if any(predicate(r) for r in last):
            return last
        time.sleep(0.25)
    return last


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    global NAME, WORKFLOW_ID
    NAME = f"hook-sign-e2e-{int(time.time())}"
    server = http.server.ThreadingHTTPServer((HOST, 0), Handler)
    base = f"http://{HOST}:{server.server_address[1]}"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    backup_dir = pathlib.Path(tempfile.mkdtemp(prefix="desire-hook-sign-"))
    backup_path = backup_dir / "backup.json"
    try:
        tpl = call("POST", "/workflow/template", {"template": "load-more", "url": f"{base}/main"})
        row = tpl.get("workflow") or {}
        WORKFLOW_ID = row.get("id") or ""
        NAME = row.get("name") or NAME
        ok("创建基础工作流", bool(WORKFLOW_ID), tpl)
        fast_flow = [
            step("navigate", url=f"{base}/main"),
            step("input", selectors=["#out"], value="{{order}}"),
            step("assert", selectors=["#out"],
                 assertion={"type": "value-equals", "expected": "{{order}}"}),
        ]
        ok("写入步骤与输入声明",
           set_steps(fast_flow).get("ok") is True
           and set_inputs([{"name": "order", "defaultValue": "A-1"}]).get("ok") is True)
        enabled = call("POST", "/workflow/webhook", {"id": WORKFLOW_ID, "enabled": True})
        url = enabled.get("url") or ""
        ok("启用未签名 webhook 返回本地 URL", enabled.get("enabled") is True and bool(url), enabled)
        initial = status()
        listed_raw = call_raw("GET", "/workflow/list")
        ok("初始状态为未签名 token-only 且无密钥字段",
           initial.get("signingEnabled") is False and initial.get("authMode") == "token"
           and initial.get("secretState") == "none" and "secretHint" not in initial
           and "secret" not in initial, initial)
        listed_obj = json.loads(listed_raw)
        wf_row = next((r for r in listed_obj.get("workflows") or [] if r.get("id") == WORKFLOW_ID), {})
        ok("workflow/list 只回非秘密 webhookSigned 标记", wf_row.get("webhookSigned") is False
           and "secret" not in wf_row and "secretRef" not in wf_row, wf_row)

        # 首次 enable：默认时间戳 + 生成新密钥，只回显一次。
        enabled_signing = action("enable")
        secret_a = enabled_signing.get("secret") or ""
        ok("enable 生成签名密钥并回显一次（默认时间戳开启）",
           enabled_signing.get("ok") is True and enabled_signing.get("signingEnabled") is True
           and enabled_signing.get("authMode") == "signature"
           and enabled_signing.get("requireTimestamp") is True
           and enabled_signing.get("secretState") == "current"
           and len(secret_a) == 64 and all(c in "0123456789abcdef" for c in secret_a)
           and enabled_signing.get("secretHint") == secret_a[-4:]
           and enabled_signing.get("generatedSecret") is True, enabled_signing)
        status_raw = call_raw("GET", f"/workflow/webhook?id={urllib.parse.quote(WORKFLOW_ID)}")
        status_obj = json.loads(status_raw)
        list_raw = call_raw("GET", "/workflow/list")
        ok("普通详情与列表不返回密钥明文/token/secretRef",
           "secret" not in status_obj
           and status_obj.get("secret") is None and "secretRef" not in status_obj
           and secret_a not in status_raw and secret_a not in list_raw
           and "secretRef" not in status_raw and "secretRef" not in list_raw,
           status_obj)
        ok("状态显示短指纹且无独立 token 字段（仅 url 内地址）",
           status_obj.get("secretHint") == secret_a[-4:]
           and "token" not in status_obj and status_obj.get("url") == url
           and status_raw.count(url.rsplit("/", 1)[-1]) == 1, status_obj)

        # set 设置已知密钥；旧当前密钥立即失效。
        set_resp = action("set", secret=SECRET_B)
        ok("set 设置已有密钥不回显明文并更新指纹",
           set_resp.get("ok") is True and set_resp.get("signingEnabled") is True
           and set_resp.get("secretHint") == SECRET_B[-4:]
           and "secret" not in set_resp, set_resp)
        raw_a = b'{"order":"OLD-A"}'
        status_a, body_a, _, _, _, _ = post_signed(url, raw_a, SECRET_A)
        ok("set 后上一密钥立即失效（401 通用体）",
           status_a == 401 and body_a == {"ok": False, "error": "invalid signature"},
           (status_a, body_a))

        # 合法签名 → 202 → 运行历史成功。
        before_run_ids = {r.get("id") for r in runs()}
        raw_good = b'{"order":"GOOD-1"}'
        st, body, _, _, _, _ = post_signed(url, raw_good, SECRET_B)
        ok("合法时间戳+HMAC 返回 202 accepted",
           st == 202 and body.get("accepted") is True and body.get("workflowID") == WORKFLOW_ID,
           (st, body))
        got = wait_run(lambda r: r.get("id") not in before_run_ids and r.get("trigger") == "webhook"
                       and r.get("ok") is True, timeout=15)
        ok("签名请求真正执行并写入 trigger=webhook 历史",
           any(r.get("id") not in before_run_ids and r.get("trigger") == "webhook"
               and r.get("ok") is True and len(r.get("steps") or []) == 3 for r in got),
           got[:1])
        baseline_runs = len(runs())

        # 认证失败矩阵：401 通用体、不执行；错误签名不占重放缓存。
        raw_bad = b'{"order":"BAD-1"}'
        ts_now = int(time.time())
        failures = []
        # 缺时间戳
        h, _, _ = signed_headers(SECRET_B, raw_bad, ts=ts_now, sign_timestamp=False,
                                 include_timestamp=False)
        failures.append(("missing-ts", send_http(url, raw_bad, h)))
        # 非法时间戳
        h, _, _ = signed_headers(SECRET_B, raw_bad, ts=ts_now, timestamp_header="abc")
        failures.append(("invalid-ts", send_http(url, raw_bad, h)))
        # 过期/未来时间戳
        h, _, _ = signed_headers(SECRET_B, raw_bad, ts=ts_now - 301)
        failures.append(("stale-ts", send_http(url, raw_bad, h)))
        h, _, _ = signed_headers(SECRET_B, raw_bad, ts=ts_now + 301)
        failures.append(("future-ts", send_http(url, raw_bad, h)))
        # 缺签名
        h, _, _ = signed_headers(SECRET_B, raw_bad, ts=ts_now, include_signature=False)
        failures.append(("missing-sig", send_http(url, raw_bad, h)))
        # 错签名
        h, _, _ = signed_headers(SECRET_B, raw_bad, ts=ts_now, signature_override="sha256=" + "0" * 64)
        failures.append(("wrong-sig", send_http(url, raw_bad, h)))
        ok("六类认证失败均为 401 且响应体通用不含原因码/密钥",
           all(st == 401 and body == {"ok": False, "error": "invalid signature"}
               and SECRET_B not in json.dumps(body) for _, (st, body, _) in failures), failures)
        time.sleep(0.4)
        ok("认证失败不触发行运行且不新增历史",
           len(runs()) == baseline_runs, (baseline_runs, len(runs())))
        ok("最近认证失败只回原因码+时间，不含请求 body/密钥/签名",
           (lambda cur: cur.get("lastAuthFailure", {}).get("reason") == "invalid-signature"
            and "BAD-1" not in json.dumps(cur) and SECRET_B not in json.dumps(cur)
            and "sha256=" not in json.dumps(cur))(status()),
           status().get("lastAuthFailure"))
        # 缺时间戳/错签名分别诊断（通过随后再发一次）
        h, _, _ = signed_headers(SECRET_B, raw_bad, ts=ts_now, sign_timestamp=False,
                                 include_timestamp=False)
        send_http(url, raw_bad, h)
        ok("缺时间戳诊断码为 missing-timestamp",
           status().get("lastAuthFailure", {}).get("reason") == "missing-timestamp",
           status().get("lastAuthFailure"))
        h, _, _ = signed_headers(SECRET_B, raw_bad, ts=ts_now, include_signature=False)
        send_http(url, raw_bad, h)
        ok("缺签名诊断码为 missing-signature",
           status().get("lastAuthFailure", {}).get("reason") == "missing-signature",
           status().get("lastAuthFailure"))

        # 错签名不写缓存：同 body/同时间戳先错签 401，再正确签名 202；随后重复 401 replay。
        raw_replay = b'{"order":"REPLAY-1"}'
        ts_replay = int(time.time())
        h_bad, _, _ = signed_headers(SECRET_B, raw_replay, ts=ts_replay,
                                    signature_override="sha256=" + "f" * 64)
        st_bad, body_bad, _ = send_http(url, raw_replay, h_bad)
        before_replay_ids = {r.get("id") for r in runs()}
        h_good, _, _ = signed_headers(SECRET_B, raw_replay, ts=ts_replay)
        st_good, body_good, _ = send_http(url, raw_replay, h_good)
        ok("错签名不消费重放缓存：同时间戳随后正确签名成功",
           st_bad == 401 and st_good == 202 and body_good.get("accepted") is True,
           (st_bad, st_good, body_good))
        wait_run(lambda r: r.get("id") not in before_replay_ids and r.get("ok") is True, timeout=15)
        count_before_replay = len(runs())
        st_dup, body_dup, _ = send_http(url, raw_replay, h_good)
        time.sleep(0.4)
        ok("已接受请求窗口内重放返回 401 replay-detected 且不再执行",
           st_dup == 401 and body_dup == {"ok": False, "error": "invalid signature"}
           and len(runs()) == count_before_replay
           and status().get("lastAuthFailure", {}).get("reason") == "replay-detected",
           (st_dup, body_dup, len(runs()), count_before_replay))

        # 轮换（默认宽限 24h）：新密钥回显一次；旧/新密钥均可用。
        rotated = action("rotate", graceHours=24)
        secret_c = rotated.get("secret") or ""
        expires = rotated.get("previousSecretExpiresAt") or 0
        ok("轮换生成新密钥并给出旧密钥宽限到期与短指纹",
           rotated.get("ok") is True and len(secret_c) == 64 and secret_c != SECRET_B
           and rotated.get("secretHint") == secret_c[-4:]
           and rotated.get("previousSecretHint") == SECRET_B[-4:]
           and abs(expires - (time.time() + 24 * 3600)) < 60
           and rotated.get("graceHours") == 24, rotated)
        before_rot = {r.get("id") for r in runs()}
        st_old, body_old, _, _, _, _ = post_signed(url, b'{"order":"ROT-OLD"}', SECRET_B)
        wait_new_run(before_rot)
        before_rot_new = {r.get("id") for r in runs()}
        st_new, body_new, _, _, _, _ = post_signed(url, b'{"order":"ROT-NEW"}', secret_c)
        wait_new_run(before_rot_new)
        ok("轮换宽限内旧密钥与新密钥均接受 202",
           st_old == 202 and body_old.get("accepted") is True
           and st_new == 202 and body_new.get("accepted") is True, (st_old, body_old, st_new, body_new))
        st_wrong_c, _, _, _, _, _ = post_signed(url, b'{"order":"ROT-OLD2"}', SECRET_A)
        ok("轮换后更早一代密钥仍拒绝", st_wrong_c == 401, st_wrong_c)

        # retire 立即撤销旧密钥。
        retired = action("retire")
        after_retire = status()
        ok("retire 清掉旧密钥指纹/到期",
           retired.get("ok") is True and retired.get("previousSecretCleared") is True
           and "previousSecretHint" not in after_retire
           and "previousSecretExpiresAt" not in after_retire, (retired, after_retire))
        st_retired, _, _, _, _, _ = post_signed(url, b'{"order":"RET-OLD"}', SECRET_B)
        before_ret = {r.get("id") for r in runs()}
        st_current, body_current, _, _, _, _ = post_signed(url, b'{"order":"RET-NEW"}', secret_c)
        wait_new_run(before_ret)
        ok("retire 后旧密钥立即失效、当前密钥仍有效",
           st_retired == 401 and st_current == 202 and body_current.get("accepted") is True,
           (st_retired, st_current))

        # 零宽限轮换：旧密钥立即失效。
        zero = action("rotate", graceHours=0)
        secret_d = zero.get("secret") or ""
        ok("零宽限轮换不保留旧密钥",
           zero.get("ok") is True and len(secret_d) == 64
           and "previousSecretHint" not in zero
           and "previousSecretExpiresAt" not in zero, zero)
        st_prev_zero, _, _, _, _, _ = post_signed(url, b'{"order":"ZERO-OLD"}', secret_c)
        before_zero = {r.get("id") for r in runs()}
        st_zero_new, body_zero_new, _, _, _, _ = post_signed(url, b'{"order":"ZERO-NEW"}', secret_d)
        wait_new_run(before_zero)
        ok("零宽限后旧密钥立即拒绝、新密钥有效",
           st_prev_zero == 401 and st_zero_new == 202 and body_zero_new.get("accepted") is True,
           (st_prev_zero, st_zero_new))

        # requireTimestamp 关闭/恢复。
        off = action("enable", requireTimestamp=False)
        raw_body_only = b'{"order":"NO-TS"}'
        h_off, _, _ = signed_headers(secret_d, raw_body_only, sign_timestamp=False,
                                     include_timestamp=False)
        before_off = {r.get("id") for r in runs()}
        st_off, body_off, _ = send_http(url, raw_body_only, h_off)
        wait_new_run(before_off)
        ok("关闭时间戳后 body-only 签名（无时间戳头）可接受",
           off.get("ok") is True and off.get("requireTimestamp") is False
           and st_off == 202 and body_off.get("accepted") is True, (off, st_off, body_off))
        on = action("enable", requireTimestamp=True)
        raw_no_ts2 = b'{"order":"NO-TS-2"}'
        h_on, _, _ = signed_headers(secret_d, raw_no_ts2, sign_timestamp=False,
                                    include_timestamp=False)
        st_no_ts, body_no_ts, _ = send_http(url, raw_no_ts2, h_on)
        ok("恢复时间戳后缺少时间戳头返回 401",
           on.get("ok") is True and on.get("requireTimestamp") is True
           and st_no_ts == 401 and body_no_ts == {"ok": False, "error": "invalid signature"},
           (on, st_no_ts, body_no_ts))

        # 忙时 429 Retry-After:1 且不消费重放：慢步骤首请求占位，第二请求 429；
        # 首请求结束后原样重发第二请求应 202 而不是 replay 401。
        slow_flow = [
            step("navigate", url=f"{base}/slow"),
            step("waitFor", selectors=["#slow"], timeoutSeconds=10),
            step("input", selectors=["#out"], value="{{order}}"),
        ]
        ok("写入 slow 步骤", set_steps(slow_flow).get("ok") is True)
        before_busy = {r.get("id") for r in runs()}
        before_busy_ok = len([r for r in runs() if r.get("trigger") == "webhook" and r.get("ok") is True])
        raw_busy1 = b'{"order":"BUSY-1"}'
        raw_busy2 = b'{"order":"BUSY-2"}'
        ts_busy = int(time.time())
        h_busy1, _, _ = signed_headers(secret_d, raw_busy1, ts=ts_busy)
        h_busy2, _, _ = signed_headers(secret_d, raw_busy2, ts=ts_busy)
        st_b1, body_b1, _ = send_http(url, raw_busy1, h_busy1)
        st_b2, body_b2, hdr_b2 = send_http(url, raw_busy2, h_busy2)
        ok("单飞忙时返回 429 + Retry-After:1",
           st_b1 == 202 and body_b1.get("accepted") is True
           and st_b2 == 429 and body_b2.get("error") == "workflow busy"
           and hdr_b2.get("retry-after") == "1", (st_b1, st_b2, hdr_b2))
        wait_run(lambda r: r.get("id") not in before_busy and r.get("trigger") == "webhook"
                 and r.get("ok") is True and len(r.get("steps") or []) == 3, timeout=20)
        # 首请求完成后再原样重发 BUSY-2（同时间戳/同签名）：429 没消费重放。
        st_b2_retry, body_b2_retry, _ = send_http(url, raw_busy2, h_busy2)
        ok("429 不消费重放：同一签名稍后重试成功 202",
           st_b2_retry == 202 and body_b2_retry.get("accepted") is True
           and body_b2_retry.get("workflowID") == WORKFLOW_ID,
           (st_b2_retry, body_b2_retry))
        wait_ok_count(before_busy_ok + 2, timeout=25)

        # 备份导出剥离 token/secretRef/明文密钥，保留非秘密签名标记。
        exported = call("POST", "/backup/export", {"path": str(backup_path)}, timeout=120)
        raw_backup = backup_path.read_text(encoding="utf-8") if backup_path.is_file() else ""
        token = url.rsplit("/", 1)[-1]
        archive = json.loads(raw_backup) if raw_backup else {}
        wf_payloads = json.loads(base64.b64decode(
            (archive.get("payloads") or {}).get("workflows") or "e30=").decode("utf-8"))
        exported_wf = next((w for w in wf_payloads if w.get("id") == WORKFLOW_ID), {})
        exported_wh = exported_wf.get("webhook") or {}
        ok("备份导出工作流剥离 token/secretRef/明文密钥并关闭监听",
           exported.get("ok") is True and raw_backup
           and token not in raw_backup and secret_d not in raw_backup
           and SECRET_B not in raw_backup and "secretRef" not in raw_backup
           and exported_wh.get("token") == "" and exported_wh.get("enabled") is False
           and exported_wh.get("signingEnabled") is True
           and "secretRef" not in exported_wh,
           (exported.get("ok"), exported_wh))

        # 删除工作流：旧 URL 失效；导入备份后关闭监听、新 token、无悬空引用。
        deleted = call("POST", "/workflow/delete", {"id": WORKFLOW_ID})
        st_after_delete, _, _ = send_http(url, raw_busy1,
                                          signed_headers(secret_d, raw_busy1)[0])
        ok("删除工作流后旧 URL 失效（404 或监听停止连接拒绝）",
           deleted.get("ok") is True and st_after_delete in (404, 0), (deleted, st_after_delete))
        imported = call("POST", "/backup/import", {
            "path": str(backup_path), "mode": "replace", "domains": ["workflows"],
        }, timeout=120)
        ok("导入备份 workflows 域成功", imported.get("ok") is True, imported)
        after_import = status()
        imported_summary = workflow() or {}
        ok("导入后关闭监听、保留签名标记但无密钥引用（不可启用）",
           after_import.get("enabled") is False and after_import.get("signingEnabled") is True
           and after_import.get("secretState") == "unavailable"
           and after_import.get("authMode") == "credentialsUnavailable"
           and imported_summary.get("webhookEnabled") is False
           and imported_summary.get("webhookSigned") is True, (after_import, imported_summary))
        rejected_enable = call("POST", "/workflow/webhook", {"id": WORKFLOW_ID, "enabled": True})
        ok("导入后未重配密钥前禁止启用监听",
           rejected_enable.get("ok") is False
           and "signing key" in str(rejected_enable.get("error")), rejected_enable)
        repaired = action("rotate", graceHours=0)
        repaired_secret = repaired.get("secret") or ""
        ok("导入后轮换生成本机新密钥恢复可用凭据",
           repaired.get("ok") is True and repaired.get("signingEnabled") is True
           and repaired.get("secretState") == "current"
           and len(repaired_secret) == 64, repaired)
        reenabled = call("POST", "/workflow/webhook", {"id": WORKFLOW_ID, "enabled": True})
        new_url = reenabled.get("url") or ""
        ok("恢复密钥后可启用监听并生成本机新 URL",
           reenabled.get("enabled") is True and bool(new_url) and new_url != url, reenabled)
        set_steps(fast_flow)
        before_re = {r.get("id") for r in runs()}
        st_re, body_re, _, _, _, _ = post_signed(new_url, b'{"order":"RE-1"}', repaired_secret)
        ok("导入恢复并重配密钥后合法签名请求可执行",
           st_re == 202 and body_re.get("accepted") is True, (st_re, body_re))
        wait_run(lambda r: r.get("id") not in before_re and r.get("trigger") == "webhook"
                 and r.get("ok") is True, timeout=15)

        shot = call("GET", "/panel/snapshot?name=workflowwebhook", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("workflowwebhook 离屏快照（含签名/指纹/宽限区，无密钥）拍得出来",
           shot_path.is_file() and shot_path.stat().st_size > 1500
           and shot.get("enabled") is True and shot.get("signed") is True
           and secret_d not in json.dumps(shot), shot)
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
        try:
            for item in backup_dir.glob("*"):
                item.unlink()
            backup_dir.rmdir()
        except Exception:
            pass
    failed = [label for label, good in checks if not good]
    print(f"\n工作流 Webhook 签名/轮换 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
