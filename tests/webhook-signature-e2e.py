#!/usr/bin/env python3
r"""Webhook HMAC 签名校验 E2E（v0.9.27 ④-1）。

任务 A（显式密钥 + 默认节流）：缺/错/错 body 签名 401 且不触发/不更新
lastTriggeredAt/不占节流，紧接着合法签名 200 fired。任务 B（requireSignature 自动
生成 + minIntervalSeconds=0）：非 UTF-8 原始字节验签、条件不匹配 + 合法签名
conditions-unmet、验签失败优先于条件、rotate 旧签名 401/新签名通过、disable 后
无签名可触发、triggers 只给 hint 不含完整密钥、非法 secret/非 webhook 被拒、
agenttasks 快照。

用法：python3 tests/webhook-signature-e2e.py（bash tests/run-targeted.sh webhook-signature）
前置：封闭实例（run-targeted 起）。不占前台。
"""
import hashlib
import hmac
import json
import pathlib
import sys
import time
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def sign(secret, body: bytes) -> str:
    return "sha256=" + hmac.new(secret.encode(), body, hashlib.sha256).hexdigest()


def post_raw(url, body: bytes, signature=None, content_type="application/json"):
    req = urllib.request.Request(url, data=body, method="POST",
                                 headers={"Content-Type": content_type})
    if signature is not None:
        req.add_header("X-Desire-Signature-256", signature)
    try:
        with opener.open(req, timeout=10) as resp:
            return resp.status, json.loads(resp.read().decode() or "{}")
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
        try:
            return exc.code, json.loads(raw or "{}")
        except Exception:
            return exc.code, {"raw": raw[:120]}


def triggers():
    return call("GET", "/agent/tasks/triggers")


def row_for(payload, name):
    return next((r for r in payload.get("triggers") or [] if r.get("name") == name), None)


def wait_row(name, pred, timeout=8):
    deadline = time.time() + timeout
    while time.time() < deadline:
        row = row_for(triggers(), name)
        if row is not None and pred(row):
            return row
        time.sleep(0.2)
    return row_for(triggers(), name) or {}


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    if (state.get("startup") or {}).get("prefs") != "isolated":
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    stamp = int(time.time())
    name_a = f"E927 sig throttle {stamp}"
    name_b = f"E927 sig behavior {stamp}"
    name_c = f"E927 sig nonwebhook {stamp}"
    for n in (name_a, name_b, name_c):
        call("POST", "/agent/tasks/remove", {"name": n})
    try:
        secret_a = "ABCDEF0123456789ABCDEF0123456789"  # 大写输入应归一为小写
        secret_a_norm = secret_a.lower()
        created = call("POST", "/agent/tasks/create", {
            "name": name_a, "prompt": "signed webhook task",
            "hours": 24, "minutes": 0,
            "trigger": {"kind": "webhook", "signingSecret": secret_a}})
        ok("显式 signingSecret 创建（大写归一为小写并回显一次）",
           created.get("ok") is True
           and created.get("signingRequired") is True
           and created.get("signingSecret") == secret_a_norm
           and created.get("signingSecretHint") == secret_a_norm[-4:],
           created)
        row_a = wait_row(name_a, lambda r: bool(r.get("webhookURL")))
        raw_triggers = json.dumps(triggers(), ensure_ascii=False)
        ok("triggers 行带 signingRequired/hint 且不含完整密钥",
           row_a.get("signingRequired") is True
           and row_a.get("signingSecretHint") == secret_a_norm[-4:]
           and secret_a_norm not in raw_triggers
           and "signingSecret\"" not in raw_triggers,
           row_a)
        url_a = row_a.get("webhookURL") or ""

        bad_create = call("POST", "/agent/tasks/create", {
            "name": name_a + " bad", "prompt": "bad",
            "hours": 24, "minutes": 0,
            "trigger": {"kind": "webhook", "signingSecret": "xyz"}})
        ok("非法 signingSecret 创建被拒", bool(bad_create.get("error")), bad_create)

        body_a = json.dumps({"event": "ping"}).encode()
        before_a = wait_row(name_a, lambda r: bool(r.get("webhookURL")))
        status, body = post_raw(url_a, body_a)
        row_after_missing = wait_row(name_a, lambda r: r.get("lastSkipReason") == "signature-invalid")
        ok("缺签名 401 固定响应且不触发/不更新 lastTriggeredAt",
           status == 401 and body == {"ok": False, "error": "invalid signature"}
           and row_after_missing.get("lastTriggeredAt") is None
           and not row_after_missing.get("lastTriggeredAt")
           and row_after_missing.get("lastSkipReason") == "signature-invalid",
           (status, body, row_after_missing))
        status, body = post_raw(url_a, body_a, "sha256=" + "0" * 64)
        ok("错签名 401", status == 401 and body.get("error") == "invalid signature", (status, body))
        status, body = post_raw(url_a, body_a, sign(secret_a_norm, body_a + b"x"))
        ok("错 body 签名 401", status == 401, (status, body))
        row_still = row_for(triggers(), name_a) or {}
        status, body = post_raw(url_a, body_a, sign(secret_a_norm, body_a))
        ok("失败请求不占节流：紧接着合法签名 200 fired 并清 skip reason",
           status == 200 and body == {"ok": True, "fired": True}
           and row_still.get("lastTriggeredAt") is None,
           (status, body, row_still))
        fired_a = wait_row(name_a, lambda r: isinstance(r.get("lastTriggeredAt"), (int, float)))
        ok("合法签名触发后 lastTriggeredAt 更新且 skip reason 清除",
           isinstance(fired_a.get("lastTriggeredAt"), (int, float))
           and not fired_a.get("lastSkipReason"),
           fired_a)

        conditions = [{"path": "event", "op": "equals", "value": "deploy"}]
        created_b = call("POST", "/agent/tasks/create", {
            "name": name_b, "prompt": "behavior task",
            "hours": 24, "minutes": 0,
            "trigger": {"kind": "webhook", "requireSignature": True,
                        "minIntervalSeconds": 0}})
        secret_b = created_b.get("signingSecret") or ""
        ok("requireSignature=true 自动生成 64 位 hex 密钥",
           created_b.get("ok") is True and len(secret_b) == 64
           and secret_b == secret_b.lower()
           and all(c in "0123456789abcdef" for c in secret_b),
           created_b)
        row_b = wait_row(name_b, lambda r: bool(r.get("webhookURL")))
        ok("B triggers 行 hint 匹配且不回显完整密钥",
           row_b.get("signingSecretHint") == secret_b[-4:]
           and secret_b not in json.dumps(triggers(), ensure_ascii=False),
           row_b)
        url_b = row_b.get("webhookURL") or ""

        call("POST", "/agent/tasks/create", {
            "name": name_c, "prompt": "no webhook",
            "hours": 24, "minutes": 0})
        bad_set = call("POST", "/agent/tasks/webhook/signing",
                       {"name": name_b, "action": "set", "secret": "short"})
        bad_action = call("POST", "/agent/tasks/webhook/signing",
                          {"name": name_b, "action": "bogus"})
        not_webhook = call("POST", "/agent/tasks/webhook/signing",
                           {"name": name_c, "action": "enable"})
        ok("非法 secret/未知 action/非 webhook 任务被拒",
           bad_set.get("ok") is False and bool(bad_set.get("error"))
           and bad_action.get("ok") is False and bool(bad_action.get("error"))
           and not_webhook.get("ok") is False and bool(not_webhook.get("error")),
           (bad_set, bad_action, not_webhook))

        raw_body = b'{"event":"deploy","bin":"\xff\xfe\x00\x41"}'
        status, body = post_raw(url_b, raw_body, sign(secret_b, raw_body))
        ok("非 UTF-8 请求体按原始字节验签通过",
           status == 200 and body.get("fired") is True, (status, body))

        set_conditions = call("POST", "/agent/tasks/conditions",
                              {"name": name_b, "conditions": conditions})
        ok("给任务 B 写入触发条件", set_conditions.get("ok") is True, set_conditions)
        unmet = json.dumps({"event": "other"}).encode()
        status, body = post_raw(url_b, unmet, sign(secret_b, unmet))
        row_unmet = wait_row(name_b, lambda r: str(r.get("lastSkipReason", "")).startswith("conditions-unmet"))
        ok("合法签名 + 条件不匹配返回 200 conditions-unmet 并记 skip reason",
           status == 200 and body == {"ok": True, "fired": False, "reason": "conditions-unmet"}
           and str(row_unmet.get("lastSkipReason", "")).startswith("conditions-unmet"),
           (status, body, row_unmet))
        last_triggered_before = row_unmet.get("lastTriggeredAt")
        status, body = post_raw(url_b, unmet, sign(secret_b, unmet + b"1"))
        ok("验签失败优先于条件评估（条件不匹配也先 401）",
           status == 401 and body.get("error") == "invalid signature"
           and (row_for(triggers(), name_b) or {}).get("lastTriggeredAt") == last_triggered_before,
           (status, body))

        rotated = call("POST", "/agent/tasks/webhook/signing",
                       {"name": name_b, "action": "rotate", "graceHours": 0})
        new_secret = rotated.get("signingSecret") or ""
        deploy_body = json.dumps({"event": "deploy"}).encode()
        old_res = post_raw(url_b, deploy_body, sign(secret_b, deploy_body))
        new_res = post_raw(url_b, deploy_body, sign(new_secret, deploy_body))
        ok("rotate 后旧签名 401、新签名 200 触发",
           rotated.get("ok") is True and len(new_secret) == 64 and new_secret != secret_b
           and old_res[0] == 401
           and new_res[0] == 200 and new_res[1].get("fired") is True,
           (rotated, old_res, new_res))

        disabled = call("POST", "/agent/tasks/webhook/signing",
                        {"name": name_b, "action": "disable"})
        row_disabled = wait_row(name_b, lambda r: r.get("signingRequired") is False)
        plain_res = post_raw(url_b, deploy_body, None)
        ok("disable 后 signingRequired=false 且无签名可触发",
           disabled.get("ok") is True and disabled.get("signingRequired") is False
           and "signingSecret" not in disabled
           and row_disabled.get("signingRequired") is False
           and plain_res[0] == 200 and plain_res[1].get("fired") is True,
           (disabled, row_disabled, plain_res))

        set_res = call("POST", "/agent/tasks/webhook/signing", {
            "name": name_b, "action": "set",
            "secret": "FEDCBA9876543210FEDCBA9876543210"})
        old_rot = post_raw(url_b, deploy_body, sign(secret_b, deploy_body))
        set_body = post_raw(url_b, deploy_body, sign(set_res.get("signingSecret") or "", deploy_body))
        ok("set 校验并归一密钥；重新启用后旧密钥失效、新密钥通过",
           set_res.get("ok") is True
           and set_res.get("signingSecret") == "fedcba9876543210fedcba9876543210"
           and old_rot[0] == 401
           and set_body[0] == 200 and set_body[1].get("fired") is True,
           (set_res, old_rot, set_body))

        shot = call("GET", "/panel/snapshot?name=agenttasks", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("agenttasks 快照可拍（含签名任务卡）",
           shot_path.is_file() and shot_path.stat().st_size > 1000,
           json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))
        editor_shot = call("GET", "/panel/snapshot?name=agenttaskeditor", timeout=60)
        editor_path = pathlib.Path(editor_shot.get("path") or "")
        ok("agenttaskeditor 快照可拍（webhook 签名表单）",
           editor_path.is_file() and editor_path.stat().st_size > 1000,
           json.dumps({k: v for k, v in editor_shot.items() if k != "path"}, ensure_ascii=False))
    finally:
        for n in (name_a, name_b, name_c, name_a + " bad"):
            try:
                call("POST", "/agent/tasks/remove", {"name": n})
            except Exception:
                pass
    failed = [label for label, good in checks if not good]
    print(f"\nWebhook HMAC 签名 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
