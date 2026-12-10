#!/usr/bin/env python3
"""钓鱼防护（Safe Browsing，v0.8.92 件 5）E2E：决策稿 §6 的验收口径，全部走桥、不依赖网络。

覆盖：
  1) 默认开启：`/diag/health` 的 `safeBrowsing == "ready"`；没填 app key 时
     只用随包本地高置信规则（仿冒品牌登录页）；
  2) 注入 fixture 名单 → ready；名单内的注册域及其子域被判警告，未列出的、
     后缀伪装的、非 http(s)、IP 字面量、本地主机一律放行；
  3) 真实导航到名单内主机：在决策点被取消（页面地址不变、不进入加载态）并挂上警告；
  4) "继续访问" = 7 天白名单 → 同一地址放行；"移除"后恢复拦截；
  5) 名单 8 天未更新 → stale 且不用名单拦截（本地规则仍生效）；清掉名单 → ready；
  6) 关闭 → off，名单在也不拦。

前置：**封闭实例**（开关与白名单写的是隔离偏好域）；名单源只有 PhishTank、要用户自己的
app key——没填 key 就没有任何远端源，全程不发网络请求。
第 3 段需要浏览器端点：不抢前台，按后台实例直接试（`--no-activate` 即可）；显示器休眠 /
会话锁定时该段跳过——这不是产品失败，解锁后复测。
用法：python3 tests/safebrowsing-e2e.py    （或 bash tests/run-targeted.sh --no-activate safebrowsing）
"""

import json
import pathlib
import sys
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir, state  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []
BAD = "desire-sb-fixture.co.uk"


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=30) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def sb(action=None, **fields):
    return call("POST", "/safebrowsing", {"action": action, **fields})


def verdict(url):
    return sb("check", url=url).get("verdict")


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）：本脚本会改钓鱼防护的偏好")
        return 2

    # ── 1. 默认开启 + 本地规则 ──
    health = call("GET", "/diag/health")
    ok("默认开启：/diag/health safeBrowsing == ready", health.get("safeBrowsing") == "ready",
       health.get("safeBrowsing"))
    base = call("GET", "/safebrowsing")
    ok("默认开启：enabled == true", base.get("enabled") is True)
    ok("默认开启：本地规则生效", base.get("localRules") is True)
    # 名单源只有 PhishTank 且要用户自己的 app key：没填 key 就没有远端源、不会联网。
    ok("没填 app key → 没有远端名单源", base.get("phishTankEnabled") is False, base.get("sources"))
    deadline = time.time() + 20
    while time.time() < deadline:
        base = call("GET", "/safebrowsing")
        if base.get("resolverReady"):
            break
        time.sleep(0.25)
    ok("随包 Public Suffix List 解析完成（默认开启后）", base.get("resolverReady") is True)
    local = sb("check", url="https://appleid-verify.com/signin")
    ok("本地规则：品牌仿冒登录页 → 警告", local.get("verdict") == "warn", local.get("verdict"))
    ok("本地规则：来源写明 Local rules", local.get("matchedSource") == "Local rules",
       local.get("matchedSource"))
    ok("本地规则：官方域子域放行", verdict("https://accounts.google.com/") == "allow")
    ok("本地规则：只是含品牌词 → 放行", verdict("https://myapple.com/") == "allow")
    ok("未注入名单时 fixture 域不拦", verdict(f"https://{BAD}/") == "allow")

    # 关闭后连本地规则也不拦。
    sb("fixture", domains=[BAD])
    ok("关闭前：名单内域名 → 警告", verdict(f"https://{BAD}/") == "warn")
    s = sb("disable")
    ok("关闭 → off", s.get("health") == "off", s.get("health"))
    ok("关闭时名单在也不拦", verdict(f"https://{BAD}/") == "allow")
    ok("关闭时本地规则也不拦", verdict("https://appleid-verify.com/") == "allow")
    ok("关闭时 /diag/health → off", call("GET", "/diag/health").get("safeBrowsing") == "off")

    # ── 2. 重新打开 → 注入名单 → 判定 ──
    sb("clearFixture")
    s = sb("enable")
    ok("重新打开且没有远端名单 → ready（本地规则）",
       s.get("enabled") is True and s.get("health") == "ready", s.get("health"))
    ok("/diag/health → ready", call("GET", "/diag/health").get("safeBrowsing") == "ready")

    sb("fixture", domains=[BAD])
    deadline = time.time() + 20
    while time.time() < deadline:
        s = call("GET", "/safebrowsing")
        if s.get("resolverReady"):
            break
        time.sleep(0.25)
    ok("注入名单后 ready", s.get("health") == "ready", s.get("health"))
    ok("/diag/health → ready", call("GET", "/diag/health").get("safeBrowsing") == "ready")

    seen = sb("check", url=f"https://{BAD}/login?a=1")
    ok("名单内的注册域 → 警告", seen.get("verdict") == "warn", seen.get("verdict"))
    ok("警告记下注册域与来源", seen.get("matchedDomain") == BAD and seen.get("matchedSource") == "fixture",
       (seen.get("matchedDomain"), seen.get("matchedSource")))
    for url, want, label in [
        (f"https://login.{BAD}/signin", "warn", "名单内注册域的子域 → 警告"),
        (f"http://{BAD}/", "warn", "http 同样警告"),
        ("https://other-sb-fixture.co.uk/", "allow", "未列出的域名 → 放行"),
        (f"https://{BAD}.evil-example.com/", "allow", "后缀伪装（名单域作为前缀）→ 放行"),
        ("desire://settings/privacy", "allow", "desire:// 内部页 → 放行"),
        ("file:///tmp/safebrowsing-e2e.html", "allow", "file:// → 放行"),
        ("http://127.0.0.1:8877/", "allow", "IP 字面量 → 放行"),
        ("http://localhost:8080/", "allow", "本地主机 → 放行"),
    ]:
        ok(label, verdict(url) == want)

    # ── 3. 真实导航（需要浏览器端点）──
    # 实例不在前台也先试：显示器亮着、会话没锁时，后台实例的导航 / executeJS 都能跑
    # （2026-12-05 实测），不必抢前台。真正跑不动（显示器休眠 / 会话锁定）时浏览器端点
    # 会挂到超时——跳过这一段，其余断言照常出结论。
    blocked = f"https://{BAD}/signin"
    try:
        fixture = pathlib.Path(instance_data_dir()) / "safebrowsing-ok.html"
        fixture.write_text("<!doctype html><title>SB-OK</title><body>local fixture</body>", encoding="utf-8")
        local = fixture.as_uri()
        call("POST", "/navigate", {"url": local})
        time.sleep(1.5)
        before = call("POST", "/execute", {"js": "location.href"}).get("result")
        ok("前置：本地 fixture 页已加载", before == local, before)

        sb("clearWarnings")
        call("POST", "/navigate", {"url": blocked})
        time.sleep(1.5)
        s = call("GET", "/safebrowsing")
        warning = s.get("lastWarning") or {}
        ok("导航到名单内主机 → 挂上警告", warning.get("url") == blocked and warning.get("domain") == BAD, warning)
        after = call("POST", "/execute", {"js": "location.href"}).get("result")
        ok("导航在决策点被取消：页面地址不变", after == local, after)
        tab = (state().get("tabs") or [{}])[state().get("selected", 0)]
        ok("不进入加载态", tab.get("loading") is False, tab.get("loading"))
    except OSError as exc:
        # URLError / 超时 / 连接重置都是 OSError 的子类。
        print(f"△ 跳过：浏览器端点无响应（{exc.__class__.__name__}）——真实导航一段未跑"
              "（显示器休眠 / 会话锁定时不是产品失败）")

    # ── 4. 继续访问（7 天白名单）与移除（只需要桥）──
    sb("proceed", domain=BAD)
    s = call("GET", "/safebrowsing")
    expiry = (s.get("whitelist") or {}).get(BAD)
    days = (expiry - time.time()) / 86400 if expiry else 0
    ok("继续访问 → 白名单记下注册域，有效期约 7 天", 6.9 <= days <= 7.1, days)
    ok("白名单内 → 同一地址放行", verdict(blocked) == "allow")
    ok("白名单按注册域：子域也放行", verdict(f"https://login.{BAD}/") == "allow")
    sb("revoke", domain=BAD)
    ok("移除后恢复拦截", verdict(blocked) == "warn")

    # ── 5. 过期与缺失 ──
    s = sb("fixture", domains=[BAD], ageDays=8)
    ok("名单 8 天未更新 → stale", s.get("health") == "stale", s.get("health"))
    ok("/diag/health → stale", call("GET", "/diag/health").get("safeBrowsing") == "stale")
    ok("名单过期 → 不拦", verdict(f"https://{BAD}/") == "allow")
    s = sb("clearFixture")
    ok("清掉名单 → ready（只剩本地规则）", s.get("health") == "ready", s.get("health"))

    # ── 6. 再关闭 ──
    sb("fixture", domains=[BAD])
    s = sb("disable")
    ok("关闭 → off", s.get("health") == "off", s.get("health"))
    ok("关闭后名单在也不拦", verdict(f"https://{BAD}/") == "allow")
    ok("关闭后 /diag/health → off", call("GET", "/diag/health").get("safeBrowsing") == "off")
    sb("clearFixture")
    sb("clearWarnings")

    failed = [label for label, passed in checks if not passed]
    print(f"\nsafebrowsing E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
