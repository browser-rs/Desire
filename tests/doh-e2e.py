#!/usr/bin/env python3
"""Secure DNS (DoH) E2E（v0.9.10 ①-1）。

本地代理开 DoH → 通过代理请求公网 host（HTTP，避免依赖 TLS 证书）→
`/proxy/local` 的 dnsQueries 增长且无回退；把 custom 指向无服务的 https
endpoint → 回退系统 DNS 仍能请求；custom http 被拒绝且代理不启动。

前置：封闭实例在跑；需要公网访问（example.com）。只测代理链路，不改网页直连。
用法：python3 tests/doh-e2e.py
（或 bash tests/run-targeted.sh doh）
"""

import json
import pathlib
import sys
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def proxy_configure(**fields):
    return call("POST", "/proxy/local", fields)


def proxy_state():
    return call("GET", "/proxy/local")


def fetch_via_proxy(port, target="http://example.com/"):
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({
        "http": f"http://127.0.0.1:{port}",
        "https": f"http://127.0.0.1:{port}",
    }))
    with opener.open(target, timeout=25) as response:
        return response.status, response.read(1024)


def main() -> int:
    if not guard_single_dev_instance():
        return 2
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    try:
        cloud = proxy_configure(enabled=True, preset="off", secureDNS="cloudflare")
        ok("DoH 代理已启动", cloud.get("running") is True
           and cloud.get("dohActive") is True, cloud)
        port = cloud.get("port")
        if not port:
            raise SystemExit(1)

        status, body = fetch_via_proxy(port)
        after = proxy_state()
        ok("经 DoH 解析的 HTTP 请求成功",
           status == 200 and b"example" in body.lower(), (status, body))
        ok("DoH 查询计数增长且无回退",
           after.get("dnsQueries", 0) > 0
           and after.get("dnsFallbacks") == 0
           and after.get("dnsFailures") == 0
           and not after.get("dohError"), after)

        fallback = proxy_configure(
            enabled=True, preset="off", secureDNS="custom",
            customDoHURL="https://127.0.0.1/dns-query")
        ok("custom DoH 配置被接受", fallback.get("dohActive") is True, fallback)
        fallback_port = fallback.get("port")
        if not fallback_port:
            raise SystemExit(1)
        status2, body2 = fetch_via_proxy(fallback_port)
        after2 = proxy_state()
        ok("DoH 不可用时回退系统 DNS 仍可请求",
           status2 == 200 and b"example" in body2.lower()
           and after2.get("dnsFallbacks", 0) >= 1, after2)

        invalid = proxy_configure(
            enabled=True, preset="off", secureDNS="custom",
            customDoHURL="http://127.0.0.1/dns-query")
        ok("custom 非 https 被拒绝且代理不启动",
           invalid.get("dohConfigured") is False
           and invalid.get("running") is False, invalid)
        ok("用户可见的 DoH 状态字段齐全",
           "secureDNS" in invalid and "dohActive" in invalid
           and "dnsQueries" in invalid and "dnsFallbacks" in invalid,
           invalid)
    finally:
        try:
            proxy_configure(enabled=False, preset="off", secureDNS="system",
                            customDoHURL="")
        except Exception:
            pass

    failed = [name for name, good in checks if not good]
    print(f"\nDoH E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
