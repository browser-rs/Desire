#!/usr/bin/env python3
"""DPP 适配包每日自动检查 E2E（v0.9.10 ③-1）。

导入一个带 https sourceURL 的本地适配包（内容与远端 raw 包不同）→ 开启
update-monitor + checkNow → report=updateAvailable、/dpp/adapters.autoUpdate
标记、包本身不被安装/改写；关闭后清理。自动化实例不弹系统通知。

前置：封闭实例 + 网络（raw.githubusercontent.com 上的 v2ex.json）。
用法：python3 tests/dpp-update-monitor-e2e.py
（或 bash tests/run-targeted.sh dpp-update-monitor）
"""

import json
import pathlib
import sys
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import e2e_guard as guard  # noqa: E402

BASE = "http://127.0.0.1:8799"
SOURCE = "https://raw.githubusercontent.com/browser-rs/Desire/main/docs/dpp-adapters/v2ex.json"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def main() -> int:
    if not guard.guard_single_dev_instance():
        return 2
    data_dir = guard.instance_data_dir()
    bundle = guard.dev_bundle()
    if not data_dir or not bundle:
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    try:
        imported = call("POST", "/dpp/adapters/install", {"url": SOURCE}, timeout=60)
        ok("远端适配包已安装", imported.get("ok") is True, imported)
        # 同包内容被自动检查判为 upToDate；改本地 notes 后重启，远端保持不变，
        # 下一次检查才应判 updateAvailable（真实走 checker 的规范化摘要）。
        target = next((p for p in pathlib.Path(data_dir).rglob("v2ex.json")), None)
        ok("找到本地适配包文件", target is not None, data_dir)
        if target is None:
            raise SystemExit(1)
        doc = json.loads(target.read_text())
        doc["notes"] = "local-e2e copy — deliberately differs from the remote package"
        target.write_text(json.dumps(doc, ensure_ascii=False))
        ok("重启以载入修改后的本地包",
           guard.quit_dev_instance() and bool(guard.launch_dev_instance(bundle, data_dir)))

        initial = call("GET", "/dpp/adapters/update-monitor")
        ok("自动检查默认关闭/无报告",
           initial.get("enabled") is False, initial)

        checked = call("POST", "/dpp/adapters/update-monitor",
                       {"enabled": True, "checkNow": True}, timeout=90)
        reports = checked.get("reports") or []
        report = next((r for r in reports if r.get("name") == "v2ex"), None)
        ok("自动检查报告 updateAvailable",
           checked.get("enabled") is True and report is not None
           and report.get("status") == "updateAvailable"
           and checked.get("lastCheck"), checked)
        ok("更新只标记、不自动安装",
           "local-e2e copy" in json.dumps(
               next((a for a in call("GET", "/dpp/adapters").get("adapters") or []
                     if a.get("name") == "v2ex"), {}), ensure_ascii=False),
           call("GET", "/dpp/adapters").get("adapters"))

        listing = call("GET", "/dpp/adapters")
        auto = listing.get("autoUpdate") or {}
        ok("列表回显自动检查摘要",
           auto.get("enabled") is True and "v2ex" in (auto.get("updates") or []),
           auto)

        disabled = call("POST", "/dpp/adapters/update-monitor", {"enabled": False})
        ok("可关闭自动检查", disabled.get("enabled") is False, disabled)
    finally:
        try:
            call("POST", "/dpp/adapters/update-monitor", {"enabled": False})
        except Exception:
            pass
        try:
            call("POST", "/dpp/adapters/remove", {"name": "v2ex"})
        except Exception:
            pass

    failed = [name for name, good in checks if not good]
    print(f"\nDPP 自动检查 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
