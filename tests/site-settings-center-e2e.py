#!/usr/bin/env python3
r"""站点设置总览 E2E（v0.9.25 ①-1）：跨四类 Store 聚合、过滤、单站/全部清理。"""
import json
import pathlib
import sys
import time
import urllib.parse
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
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


def rows():
    return call("GET", "/settings/sites").get("sites") or []


def row(host):
    return next((r for r in rows() if r.get("host") == host), None)


def main() -> int:
    guard_single_dev_instance()
    startup = (call("GET", "/state").get("startup") or {})
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    ts = int(time.time())
    a = f"site-a-{ts}.test"
    b = f"site-b-{ts}.test"
    try:
        # 给 a 写浏览覆盖/Agent 偏好/权限/记忆禁用；b 只写缩放+暗色
        call("POST", "/site-settings/zoom", {"host": a, "zoom": 1.5})
        call("POST", "/site-settings/darkmode", {"host": a, "enabled": True})
        call("POST", "/site-settings/javascript", {"host": a, "enabled": False})
        call("POST", "/site-settings/mute", {"host": a, "enabled": True})
        call("POST", "/site-settings/autoplay", {"host": a, "mode": "block"})
        call("POST", "/site-agent-prefs", {"host": a, "autoOperate": True,
                                           "requireConfirmation": True})
        call("POST", "/permissions", {"host": a, "type": "camera", "decision": "deny"})
        call("POST", "/memory/site", {"host": a, "disabled": True})
        call("POST", "/site-settings/zoom", {"host": b, "zoom": 1.25})
        call("POST", "/site-settings/darkmode", {"host": b, "enabled": True})

        ra = row(a)
        rb = row(b)
        ok("GET /settings/sites 列出两个 host", ra is not None and rb is not None, str(rows()[:3]))
        ok("a 的浏览覆盖徽标齐全",
           ra and {"zoom:150%", "dark", "js:off", "muted", "autoplay:block"} <= set(ra.get("overrides") or []),
           str(ra))
        ok("a 的 Agent 偏好徽标（需求确认压过自动操作）",
           ra and set(ra.get("agentFlags") or []) == {"agent-confirm"}, str(ra))
        ok("a 的权限徽标与记忆禁用",
           ra and "camera:deny" in (ra.get("permissions") or [])
           and all(x.endswith(":deny") for x in ra.get("permissions") or [])
           and ra.get("siteMemoryDisabled") is True, str(ra))
        ok("b 仅缩放+暗色",
           rb and set(rb.get("overrides") or []) == {"zoom:125%", "dark"}
           and not (rb.get("agentFlags") or []) and not (rb.get("permissions") or []), str(rb))

        filtered = call("GET", f"/settings/sites?q={urllib.parse.quote(a)}").get("sites") or []
        ok("?q= 过滤只剩 a", [x.get("host") for x in filtered] == [a], str([x.get("host") for x in filtered]))
        token_filtered = call("GET", "/settings/sites?q=js:off").get("sites") or []
        ok("?q= 可按徽标 token 过滤", any(x.get("host") == a for x in token_filtered), str(token_filtered))

        # 清 a：只清 a 的四类覆盖，b 保留
        cleared = call("POST", "/settings/sites/clear", {"host": a})
        ok("清 a 后 a 从总览消失、b 仍在",
           cleared.get("ok") is True and row(a) is None and row(b) is not None, str(cleared))
        perms = call("GET", "/permissions")
        ok("a 的权限规则被清除", a not in json.dumps(perms, ensure_ascii=False), str(perms)[:200])
        prefs = call("GET", "/site-agent-prefs")
        ok("a 的 Agent 偏好被清除", a not in json.dumps(prefs, ensure_ascii=False), str(prefs)[:200])
        mem = call("POST", "/memory/site", {"host": a, "disabled": False})
        ok("a 清除后可重新设置站点记忆（未报错）", mem.get("ok") is not False or "disabled" in str(mem), str(mem))
        z = call("GET", f"/site-settings?host={urllib.parse.quote(a)}")
        ok("a 缩放复位为 1.0", abs(float(z.get("zoom", 1.0)) - 1.0) < 0.001, str(z))

        # 清全部：b 也消失
        all_clear = call("POST", "/settings/sites/clear", {})
        ok("清全部后 b 消失且 total=0",
           all_clear.get("ok") is True and row(b) is None and all_clear.get("total") == 0, str(all_clear))
        ok("清全部后 get 为空", rows() == [])
    finally:
        try:
            call("POST", "/settings/sites/clear", {"host": a})
            call("POST", "/settings/sites/clear", {"host": b})
        except Exception:
            pass
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    print("site-settings-center OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
