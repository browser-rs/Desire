#!/usr/bin/env python3
"""本地同形域名规则 E2E（v0.9.18 ①-2）。

只走桥 `/safebrowsing check`（只读判定，不导航、不联网）：
punycode 同形域命中 Local rules 并带 reason；官方域、合法 IDN、白名单放行；
已有 ASCII 品牌/连字符规则不回归。

用法：python3 tests/safe-browsing-homograph-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import json
import pathlib
import sys
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []
IDN = "xn--80ak6aa92e.com"  # аррӏе.com（apple 同形）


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


def check(url):
    return call("POST", "/safebrowsing", {"action": "check", "url": url})


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）：本脚本会改钓鱼防护偏好/白名单")
        return 2
    call("POST", "/safebrowsing", {"action": "enable"})
    try:
        deadline = time.time() + 20
        while time.time() < deadline:
            if call("GET", "/safebrowsing").get("resolverReady"):
                break
            time.sleep(0.25)
        hit = check(f"https://{IDN}/login")
        ok("IDN 同形 → 警告", hit.get("verdict") == "warn", hit.get("verdict"))
        ok("来源 Local rules", hit.get("matchedSource") == "Local rules",
           hit.get("matchedSource"))
        ok("诊断 reason 写明仿冒品牌", hit.get("reason") == "lookalike of apple",
           hit.get("reason"))
        ok("大写主机仍命中",
           check(f"https://{IDN.upper()}/")["verdict"] == "warn")
        ok("尾部点仍命中",
           check(f"https://{IDN}./")["verdict"] == "warn")
        ok("官方 ASCII 域放行", check("https://apple.com/")["verdict"] == "allow")
        ok("合法 IDN（bücher）放行",
           check("https://xn--bcher-kva.com/")["verdict"] == "allow")
        ascii_rule = check("https://paypal.com.evil.cn/")
        ok("原有品牌域名嵌入规则不回归",
           ascii_rule.get("verdict") == "warn"
           and ascii_rule.get("matchedSource") == "Local rules", ascii_rule)
        ok("原有连字符品牌规则不回归",
           check("https://appleid-verify.com/")["verdict"] == "warn")

        # 白名单：继续访问 → 放行；移除 → 恢复拦截。
        call("POST", "/safebrowsing", {"action": "proceed", "domain": IDN})
        ok("白名单放行", check(f"https://{IDN}/")["verdict"] == "allow")
        call("POST", "/safebrowsing", {"action": "revoke", "domain": IDN})
        ok("撤销白名单后恢复拦截", check(f"https://{IDN}/")["verdict"] == "warn")
    finally:
        call("POST", "/safebrowsing", {"action": "revoke", "domain": IDN})
        call("POST", "/safebrowsing", {"action": "clearWarnings"})

    failed = [label for label, passed in checks if not passed]
    print(f"\n同形域名规则 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
