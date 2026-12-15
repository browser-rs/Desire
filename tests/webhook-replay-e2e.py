#!/usr/bin/env python3
r"""Webhook 2.0：时间戳防重放 + 多密钥轮换窗口 E2E（v0.9.28 ④-1）。

覆盖：requireTimestamp 创建/开关、X-Desire-Timestamp ±300s、签名载荷
`<timestamp>.<raw body>`、缺/错格式/过期/未来超窗/错签名统一 401 + skip reason、
不触发/不占节流、600s 重放缓存（同 task 拒绝、不同 task / 不同签名隔离）、
旧任务无 requireTimestamp 仍 body-only 兼容、rotate 默认 24h 宽限（旧密钥仍可用、
hint/到期）、graceHours=0 立即清旧、钳 0..168、retire、disable、密钥不泄露、
agenttasks/agenttaskeditor 快照。

用法：python3 tests/webhook-replay-e2e.py（bash tests/run-targeted.sh webhook-replay）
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


def sign_ts(secret: str, body: bytes, timestamp: int) -> str:
    payload = f"{timestamp}.".encode() + body
    return "sha256=" + hmac.new(secret.encode(), payload, hashlib.sha256).hexdigest()


def sign_body(secret: str, body: bytes) -> str:
    return "sha256=" + hmac.new(secret.encode(), body, hashlib.sha256).hexdigest()


def post_raw(url, body: bytes, signature=None, timestamp=None):
    req = urllib.request.Request(url, data=body, method="POST",
                                 headers={"Content-Type": "application/json"})
    if signature is not None:
        req.add_header("X-Desire-Signature-256", signature)
    if timestamp is not None:
        req.add_header("X-Desire-Timestamp", timestamp)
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
    suffix = str(stamp % 100000)
    names = {
        "ts": f"E928 replay ts {stamp}",
        "other": f"E928 replay other {stamp}",
        "legacy": f"E928 replay legacy {stamp}",
        "throttle": f"E928 replay throttle {stamp}",
        "rotate": f"E928 replay rotate {stamp}",
    }
    for n in names.values():
        call("POST", "/agent/tasks/remove", {"name": n})
    secret_ts = ("a" * 58) + suffix.zfill(6)
    old_rotate_secret = ("1" * 58) + suffix.zfill(6)
    current_secret = secret_ts
    known_secrets = {secret_ts, old_rotate_secret}
    try:
        created = call("POST", "/agent/tasks/create", {
            "name": names["ts"], "prompt": "replay timestamp task",
            "hours": 24, "minutes": 0,
            "trigger": {"kind": "webhook", "signingSecret": secret_ts,
                        "requireTimestamp": True, "minIntervalSeconds": 0},
        })
        ok("创建 requireTimestamp=true 任务回显 requireTimestamp/密钥 hint",
           created.get("ok") is True and created.get("requireTimestamp") is True
           and created.get("signingRequired") is True
           and created.get("signingSecret") == secret_ts
           and created.get("signingSecretHint") == secret_ts[-4:],
           created)
        row_ts = wait_row(names["ts"], lambda r: bool(r.get("webhookURL")))
        url_ts = row_ts.get("webhookURL") or ""
        raw_triggers = json.dumps(triggers(), ensure_ascii=False)
        ok("triggers 行带 requireTimestamp/hint 且不含完整密钥",
           row_ts.get("signingRequired") is True
           and row_ts.get("requireTimestamp") is True
           and row_ts.get("signingSecretHint") == secret_ts[-4:]
           and secret_ts not in raw_triggers
           and "signingSecret\"" not in raw_triggers,
           row_ts)

        now = int(time.time())
        body_a = json.dumps({"event": "ping", "n": 1}).encode()
        status, body = post_raw(url_ts, body_a, sign_ts(secret_ts, body_a, now))
        row_missing = wait_row(names["ts"], lambda r: r.get("lastSkipReason") == "timestamp-missing")
        ok("缺 timestamp 401 通用体、记 timestamp-missing、不触发",
           status == 401 and body == {"ok": False, "error": "invalid signature"}
           and row_missing.get("lastSkipReason") == "timestamp-missing"
           and not row_missing.get("lastTriggeredAt"),
           (status, body, row_missing))

        status, body = post_raw(url_ts, body_a, sign_ts(secret_ts, body_a, now), "abc")
        row_bad = wait_row(names["ts"], lambda r: r.get("lastSkipReason") == "timestamp-invalid")
        ok("非法 timestamp 格式 401 并记 timestamp-invalid",
           status == 401 and row_bad.get("lastSkipReason") == "timestamp-invalid"
           and not row_bad.get("lastTriggeredAt"),
           (status, body, row_bad))

        stale = now - 301
        status, body = post_raw(url_ts, body_a, sign_ts(secret_ts, body_a, stale), str(stale))
        row_stale = wait_row(names["ts"], lambda r: r.get("lastSkipReason") == "timestamp-stale")
        ok("过期 timestamp（-301s）401 并记 timestamp-stale",
           status == 401 and row_stale.get("lastSkipReason") == "timestamp-stale"
           and not row_stale.get("lastTriggeredAt"),
           (status, body, row_stale))

        future = now + 301
        status, body = post_raw(url_ts, body_a, sign_ts(secret_ts, body_a, future), str(future))
        row_future = wait_row(names["ts"], lambda r: r.get("lastSkipReason") == "timestamp-stale"
                              and not r.get("lastTriggeredAt"))
        ok("未来 timestamp（+301s）401 并记 timestamp-stale",
           status == 401 and row_future.get("lastSkipReason") == "timestamp-stale"
           and not row_future.get("lastTriggeredAt"),
           (status, body, row_future))

        status, body = post_raw(url_ts, body_a, sign_body(secret_ts, body_a), str(now))
        row_oldfmt = wait_row(names["ts"], lambda r: r.get("lastSkipReason") == "signature-invalid")
        ok("开启时间戳后旧 body-only 签名 401 并记 signature-invalid",
           status == 401 and row_oldfmt.get("lastSkipReason") == "signature-invalid"
           and not row_oldfmt.get("lastTriggeredAt"),
           (status, body, row_oldfmt))

        status, body = post_raw(url_ts, body_a, sign_ts(secret_ts, body_a, now), str(now))
        row_fired = wait_row(names["ts"], lambda r: isinstance(r.get("lastTriggeredAt"), (int, float)))
        ok("正确 timestamp+签名 200 fired 并更新 lastTriggeredAt",
           status == 200 and body == {"ok": True, "fired": True}
           and isinstance(row_fired.get("lastTriggeredAt"), (int, float))
           and not row_fired.get("lastSkipReason"),
           (status, body, row_fired))
        fired_at = row_fired.get("lastTriggeredAt")

        status, body = post_raw(url_ts, body_a, sign_ts(secret_ts, body_a, now), str(now))
        row_replay = wait_row(names["ts"], lambda r: r.get("lastSkipReason") == "replay-detected")
        ok("同一请求重放 401 通用体、记 replay-detected 且不重新触发",
           status == 401 and body == {"ok": False, "error": "invalid signature"}
           and row_replay.get("lastSkipReason") == "replay-detected"
           and row_replay.get("lastTriggeredAt") == fired_at,
           (status, body, row_replay, fired_at))

        body_b = json.dumps({"event": "ping", "n": 2}).encode()
        status, body = post_raw(url_ts, body_b, sign_ts(secret_ts, body_b, now), str(now))
        ok("同 timestamp 不同 body（新签名）不被误判重放",
           status == 200 and body.get("fired") is True, (status, body))

        # 不同 task 相同签名/时间戳互不影响。
        created_other = call("POST", "/agent/tasks/create", {
            "name": names["other"], "prompt": "other task",
            "hours": 24, "minutes": 0,
            "trigger": {"kind": "webhook", "signingSecret": secret_ts,
                        "requireTimestamp": True, "minIntervalSeconds": 0},
        })
        row_other = wait_row(names["other"], lambda r: bool(r.get("webhookURL")))
        url_other = row_other.get("webhookURL") or ""
        status, body = post_raw(url_other, body_a, sign_ts(secret_ts, body_a, now), str(now))
        ok("不同 task 同 timestamp/签名独立通过",
           created_other.get("ok") is True
           and status == 200 and body.get("fired") is True,
           (created_other, status, body))

        # 非法时间戳不占节流：minIntervalSeconds=3600 的合法请求仍立即 fire。
        created_throttle = call("POST", "/agent/tasks/create", {
            "name": names["throttle"], "prompt": "throttle task",
            "hours": 24, "minutes": 0,
            "trigger": {"kind": "webhook", "signingSecret": secret_ts,
                        "requireTimestamp": True, "minIntervalSeconds": 3600},
        })
        row_throttle = wait_row(names["throttle"], lambda r: bool(r.get("webhookURL")))
        url_throttle = row_throttle.get("webhookURL") or ""
        status_bad, _ = post_raw(url_throttle, body_a, None, str(now))
        status_ok, body_ok = post_raw(url_throttle, body_a,
                                      sign_ts(secret_ts, body_a, now), str(now))
        ok("验签失败不占节流：紧接着合法请求 200 fired",
           created_throttle.get("ok") is True and status_bad == 401
           and status_ok == 200 and body_ok.get("fired") is True,
           (status_bad, status_ok, body_ok))

        # 旧任务默认 requireTimestamp=false：body-only 兼容。
        created_legacy = call("POST", "/agent/tasks/create", {
            "name": names["legacy"], "prompt": "legacy task",
            "hours": 24, "minutes": 0,
            "trigger": {"kind": "webhook", "signingSecret": secret_ts,
                        "minIntervalSeconds": 0},
        })
        row_legacy = wait_row(names["legacy"], lambda r: bool(r.get("webhookURL")))
        url_legacy = row_legacy.get("webhookURL") or ""
        status, body = post_raw(url_legacy, body_a, sign_body(secret_ts, body_a))
        ok("旧任务默认 requireTimestamp=false、无 timestamp body-only 仍通过",
           created_legacy.get("ok") is True
           and created_legacy.get("requireTimestamp") is False
           and row_legacy.get("requireTimestamp") is False
           and status == 200 and body.get("fired") is True,
           (created_legacy, row_legacy, status, body))

        toggled = call("POST", "/agent/tasks/webhook/signing",
                       {"name": names["legacy"], "action": "enable", "requireTimestamp": True})
        row_toggled = wait_row(names["legacy"], lambda r: r.get("requireTimestamp") is True)
        st_old, _ = post_raw(url_legacy, body_a, sign_body(secret_ts, body_a))
        st_new, b_new = post_raw(url_legacy, body_a,
                                 sign_ts(secret_ts, body_a, now), str(now))
        ok("signing enable 可切换 requireTimestamp：旧签名 401、新签名通过",
           toggled.get("ok") is True and toggled.get("requireTimestamp") is True
           and row_toggled.get("requireTimestamp") is True
           and st_old == 401 and st_new == 200 and b_new.get("fired") is True,
           (toggled, st_old, st_new, b_new))
        call("POST", "/agent/tasks/webhook/signing",
             {"name": names["legacy"], "action": "enable", "requireTimestamp": False})
        row_legacy_off = wait_row(names["legacy"], lambda r: r.get("requireTimestamp") is False)
        st_off, b_off = post_raw(url_legacy, body_a, sign_body(secret_ts, body_a))
        ok("关闭 requireTimestamp 后恢复 body-only 兼容",
           row_legacy_off.get("requireTimestamp") is False
           and st_off == 200 and b_off.get("fired") is True,
           (row_legacy_off, st_off, b_off))

        # 多密钥轮换宽限期。
        created_rotate = call("POST", "/agent/tasks/create", {
            "name": names["rotate"], "prompt": "rotate task",
            "hours": 24, "minutes": 0,
            "trigger": {"kind": "webhook", "signingSecret": old_rotate_secret,
                        "requireTimestamp": True, "minIntervalSeconds": 0},
        })
        row_rotate = wait_row(names["rotate"], lambda r: bool(r.get("webhookURL")))
        url_rotate = row_rotate.get("webhookURL") or ""
        rotate_at = time.time()
        rotated = call("POST", "/agent/tasks/webhook/signing",
                       {"name": names["rotate"], "action": "rotate"})
        new_secret = rotated.get("signingSecret") or ""
        if new_secret:
            known_secrets.add(new_secret)
        expires = rotated.get("previousSecretExpiresAt")
        ok("rotate 默认 graceHours=24：新密钥/旧 hint/约 24h 到期",
           created_rotate.get("ok") is True
           and rotated.get("ok") is True and rotated.get("graceHours") == 24
           and len(new_secret) == 64 and new_secret != old_rotate_secret
           and rotated.get("previousSecretHint") == old_rotate_secret[-4:]
           and isinstance(expires, (int, float))
           and rotate_at + 23.5 * 3600 <= expires <= rotate_at + 24.5 * 3600,
           rotated)
        row_grace = wait_row(names["rotate"], lambda r: bool(r.get("previousSecretHint")))
        ok("triggers 行显示上一把 hint/到期且不泄露完整密钥",
           row_grace.get("previousSecretHint") == old_rotate_secret[-4:]
           and isinstance(row_grace.get("previousSecretExpiresAt"), (int, float))
           and new_secret not in json.dumps(triggers(), ensure_ascii=False)
           and old_rotate_secret not in json.dumps(triggers(), ensure_ascii=False),
           row_grace)

        body_r1 = json.dumps({"event": "rotate", "n": 1}).encode()
        body_r2 = json.dumps({"event": "rotate", "n": 2}).encode()
        ts_r1 = int(time.time())
        st_old, b_old = post_raw(url_rotate, body_r1,
                                 sign_ts(old_rotate_secret, body_r1, ts_r1), str(ts_r1))
        ts_r2 = ts_r1 + 1
        st_new, b_new = post_raw(url_rotate, body_r2,
                                 sign_ts(new_secret, body_r2, ts_r2), str(ts_r2))
        ok("宽限期内旧密钥与新密钥都验签通过",
           st_old == 200 and b_old.get("fired") is True
           and st_new == 200 and b_new.get("fired") is True,
           (st_old, b_old, st_new, b_new))

        rotated_zero = call("POST", "/agent/tasks/webhook/signing",
                            {"name": names["rotate"], "action": "rotate", "graceHours": 0})
        newest_secret = rotated_zero.get("signingSecret") or ""
        if newest_secret:
            known_secrets.add(newest_secret)
        row_zero = wait_row(names["rotate"], lambda r: not r.get("previousSecretHint"))
        body_r3 = json.dumps({"event": "rotate", "n": 3}).encode()
        body_r4 = json.dumps({"event": "rotate", "n": 4}).encode()
        ts_r3 = ts_r2 + 1
        st_zero_old, _ = post_raw(url_rotate, body_r3,
                                  sign_ts(new_secret, body_r3, ts_r3), str(ts_r3))
        ts_r4 = ts_r3 + 1
        st_zero_new, b_zero_new = post_raw(url_rotate, body_r4,
                                           sign_ts(newest_secret, body_r4, ts_r4), str(ts_r4))
        ok("graceHours=0 立即清旧密钥：上一把 401、新密钥通过",
           rotated_zero.get("ok") is True and rotated_zero.get("graceHours") == 0
           and "previousSecretHint" not in rotated_zero
           and row_zero.get("previousSecretHint") is None
           and st_zero_old == 401
           and st_zero_new == 200 and b_zero_new.get("fired") is True,
           (rotated_zero, row_zero, st_zero_old, st_zero_new, b_zero_new))

        rotated_clamp_high = call("POST", "/agent/tasks/webhook/signing",
                                  {"name": names["rotate"], "action": "rotate", "graceHours": 999})
        clamp_secret = rotated_clamp_high.get("signingSecret") or ""
        if clamp_secret:
            known_secrets.add(clamp_secret)
        rotated_clamp_low = call("POST", "/agent/tasks/webhook/signing",
                                 {"name": names["rotate"], "action": "rotate", "graceHours": -5})
        low_secret = rotated_clamp_low.get("signingSecret") or ""
        if low_secret:
            known_secrets.add(low_secret)
        ok("graceHours 钳到 0…168",
           rotated_clamp_high.get("graceHours") == 168
           and rotated_clamp_high.get("previousSecretHint") == newest_secret[-4:]
           and rotated_clamp_low.get("graceHours") == 0
           and "previousSecretHint" not in rotated_clamp_low,
           (rotated_clamp_high, rotated_clamp_low))

        # retire：先建立 previous，再 retired 后旧密钥立即 401。
        rotated_retire = call("POST", "/agent/tasks/webhook/signing",
                              {"name": names["rotate"], "action": "rotate", "graceHours": 24})
        retire_new = rotated_retire.get("signingSecret") or ""
        if retire_new:
            known_secrets.add(retire_new)
        retired = call("POST", "/agent/tasks/webhook/signing",
                       {"name": names["rotate"], "action": "retire"})
        row_retired = wait_row(names["rotate"], lambda r: not r.get("previousSecretHint"))
        body_r5 = json.dumps({"event": "retire", "n": 5}).encode()
        body_r6 = json.dumps({"event": "retire", "n": 6}).encode()
        ts_r5 = ts_r4 + 1
        st_retired_old, _ = post_raw(url_rotate, body_r5,
                                     sign_ts(low_secret, body_r5, ts_r5), str(ts_r5))
        ts_r6 = ts_r5 + 1
        st_retired_new, b_retired_new = post_raw(
            url_rotate, body_r6, sign_ts(retire_new, body_r6, ts_r6), str(ts_r6))
        ok("retire 清旧密钥：旧密钥 401、当前密钥仍通过",
           retired.get("ok") is True and retired.get("previousSecretCleared") is True
           and row_retired.get("previousSecretHint") is None
           and st_retired_old == 401
           and st_retired_new == 200 and b_retired_new.get("fired") is True,
           (retired, row_retired, st_retired_old, st_retired_new, b_retired_new))

        disabled = call("POST", "/agent/tasks/webhook/signing",
                        {"name": names["rotate"], "action": "disable"})
        row_disabled = wait_row(names["rotate"], lambda r: r.get("signingRequired") is False)
        st_plain, b_plain = post_raw(url_rotate, body_r5)
        ok("disable 清当前/旧密钥与时间戳要求，无签名可触发",
           disabled.get("ok") is True and disabled.get("signingRequired") is False
           and disabled.get("requireTimestamp") is False
           and row_disabled.get("signingRequired") is False
           and row_disabled.get("requireTimestamp") is False
           and row_disabled.get("previousSecretHint") is None
           and st_plain == 200 and b_plain.get("fired") is True,
           (disabled, row_disabled, st_plain, b_plain))

        raw_triggers = json.dumps(triggers(), ensure_ascii=False)
        ok("最终 triggers 不含任何完整密钥",
           all(s not in raw_triggers for s in known_secrets)
           and "signingSecret\"" not in raw_triggers)

        shot = call("GET", "/panel/snapshot?name=agenttasks", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("agenttasks 快照可拍",
           shot_path.is_file() and shot_path.stat().st_size > 1000,
           json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))
        editor_shot = call("GET", "/panel/snapshot?name=agenttaskeditor", timeout=60)
        editor_path = pathlib.Path(editor_shot.get("path") or "")
        ok("agenttaskeditor 快照可拍",
           editor_path.is_file() and editor_path.stat().st_size > 1000,
           json.dumps({k: v for k, v in editor_shot.items() if k != "path"}, ensure_ascii=False))
    finally:
        for n in names.values():
            try:
                call("POST", "/agent/tasks/remove", {"name": n})
            except Exception:
                pass
    failed = [label for label, good in checks if not good]
    print(f"\nWebhook 2.0 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
