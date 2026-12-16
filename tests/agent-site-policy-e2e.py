#!/usr/bin/env python3
r"""站点 × 工具三态治理 E2E（v0.9.29 ②-1）。

桥：POST /approvals/policy/site-mode 的 allow/deny/ask 落规则语义、host 归一与
非法输入拒绝、全局规则不被站点操作改动；agentsitepolicy 离屏快照。

前置：封闭实例（run-targeted 起）。不占前台。
用法：python3 tests/agent-site-policy-e2e.py（bash tests/run-targeted.sh agent-site-policy）
"""
import json
import pathlib
import sys
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
TOOL = "executeJS"
HOST = "bank.e2e.test"
HOST2 = "docs.e2e.test"


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=70):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def rows():
    return call("GET", "/approvals/policy").get("rules") or []


def site_row(tool, host):
    return next((r for r in rows()
                 if r.get("tool") == tool and r.get("host") == host), None)


def global_row(tool):
    return next((r for r in rows()
                 if r.get("tool") == tool and not r.get("host")), None)


def mode(tool, host, value):
    return call("POST", "/approvals/policy/site-mode",
                {"tool": tool, "host": host, "mode": value})


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    initial = rows()
    initial_global = global_row(TOOL)
    initial_global_mode = initial_global.get("mode") if initial_global else "ask"
    initial_sites = {(r.get("tool"), r.get("host")) for r in initial if r.get("host")}
    created = set()
    try:
        # 先立一条全局 allow，验证站点操作不碰它。
        set_global = call("POST", "/approvals/policy/mode",
                          {"tool": TOOL, "mode": "allow"})
        g = global_row(TOOL)
        ok("前置：全局 allow 已写入",
           set_global.get("ok") is True and g is not None and g.get("decision") == "allow",
           (set_global, g))

        before = rows()
        bads = [
            mode(TOOL, HOST, "block"),
            mode("  ", HOST, "deny"),
            mode(TOOL, "", "allow"),
            mode(TOOL, "https://bank.e2e.test", "allow"),
            mode(TOOL, "bank.e2e.test:443", "deny"),
            mode(TOOL, "bank.e2e.test/path", "deny"),
            mode(TOOL, "bank e2e test", "deny"),
        ]
        ok("非法 mode/工具/host 一律拒绝且规则不变",
           all(r.get("ok") is False and r.get("error") for r in bads)
           and rows() == before, [r.get("error") for r in bads])

        created.add((TOOL, HOST))
        allow = mode(TOOL, "Bank.E2E.Test.", "allow")
        ok("站点 allow 归一 host 并返回 changed=true",
           allow.get("ok") is True and allow.get("host") == HOST
           and allow.get("mode") == "allow" and allow.get("changed") is True,
           allow)
        s = site_row(TOOL, HOST)
        g = global_row(TOOL)
        ok("host 规则写入，全局 allow 原样不动",
           s is not None and s.get("decision") == "allow" and s.get("mode") == "allow"
           and g is not None and g.get("decision") == "allow",
           (s, g))

        deny = mode(TOOL, HOST, "deny")
        matching = [r for r in rows()
                    if r.get("tool") == TOOL and r.get("host") == HOST]
        ok("allow → deny 改同一条 host 规则",
           deny.get("ok") is True and deny.get("changed") is True
           and len(matching) == 1 and matching[0].get("decision") == "deny",
           (deny, matching))
        same = mode(TOOL, HOST, "deny")
        ok("同值写幂等（changed=false）",
           same.get("ok") is True and same.get("changed") is False, same)
        g = global_row(TOOL)
        ok("站点 deny 后全局仍为 allow",
           g is not None and g.get("decision") == "allow", g)

        created.add((TOOL, HOST2))
        second = mode(TOOL, HOST2, "allow")
        created.add(("click", HOST))
        other = mode("click", HOST, "deny")
        ok("可同时管理多个 host / 多个工具",
           second.get("ok") is True and other.get("ok") is True
           and site_row(TOOL, HOST2) is not None
           and site_row("click", HOST) is not None
           and global_row("click") is None,
           (second, other))

        ask = mode(TOOL, HOST, "ask")
        g = global_row(TOOL)
        ok("ask 删除 host 覆盖并回落到全局 allow",
           ask.get("ok") is True and ask.get("changed") is True
           and site_row(TOOL, HOST) is None
           and g is not None and g.get("decision") == "allow",
           (ask, g))
        ask_again = mode(TOOL, HOST, "ask")
        ok("无覆盖时 ask 幂等（changed=false）",
           ask_again.get("ok") is True and ask_again.get("changed") is False, ask_again)
        ok("删除一个站点的覆盖不影响其他站点",
           site_row(TOOL, HOST2) is not None and site_row("click", HOST) is not None)

        shot = call("GET", "/panel/snapshot?name=agentsitepolicy", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("agentsitepolicy 离屏快照拍得出来",
           shot_path.is_file() and shot_path.stat().st_size > 1000
           and shot.get("overrides") == 2,
           json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))
    finally:
        for tool, host in list(created):
            if (tool, host) in initial_sites:
                continue
            try:
                call("POST", "/approvals/policy/remove", {"tool": tool, "host": host})
            except Exception:
                pass
        try:
            if initial_global is None:
                call("POST", "/approvals/policy/remove", {"tool": TOOL})
            else:
                call("POST", "/approvals/policy/mode",
                     {"tool": TOOL, "mode": initial_global_mode})
        except Exception:
            pass
    failed = [label for label, good in checks if not good]
    print(f"\n站点 × 工具三态 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
