#!/usr/bin/env python3
"""同步失败分类/下一步/逐域重试 E2E（v0.9.34 B-05）。

覆盖：/sync/status 结构化 failure 字段与旧键兼容、DEBUG 注入五种失败（offline/auth/
server-update/conflict/decrypt）、failureCount/健康不假绿、/sync/retry 参数校验与
未登录拒绝、冲突解析失败保留错误码、syncfailures 离屏快照。

用法：python3 tests/sync-failure-nextstep-e2e.py（bash tests/run-targeted.sh sync-failure-nextstep）
前置：封闭实例（run-targeted 起）。不占前台、不访问真实同步服务。
"""
import json
import os
import pathlib
import sys
import time
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def seed(domain, kind, action, **extra):
    body = {"domain": domain, "kind": kind, "action": action}
    body.update(extra)
    return call("POST", "/diag/sync-failure", body)


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    tag = str(int(time.time() * 1000))
    try:
        cleared = call("POST", "/diag/sync-failure", {"action": "clear"})
        ok("清理 DEBUG 失败注入成功", cleared.get("ok") is True, cleared)
        status = call("GET", "/sync/status")
        old_keys = {"auth", "syncing", "lastSyncAt", "lastError", "enabled", "cursors",
                    "pendingDeletions", "domains"}
        ok("旧 /sync/status 顶层键保持", old_keys.issubset(set(status.keys())), status)
        ok("初始 failureCount=0 且无失败", status.get("failureCount") == 0, status)
        domains = status.get("domains") or {}
        ok("逐域结构含 dirty/status/enabled/failure/pendingDeletes（旧键保留）",
           all(isinstance(domains.get(d), dict)
               and {"enabled", "dirty", "status", "failure", "pendingDeletes"}
                   .issubset(set(domains[d].keys()))
               for d in ("bookmarks", "history", "whiteboard")),
           {k: domains.get(k) for k in ("bookmarks", "history", "whiteboard")})

        now = time.time()
        seeded = seed("bookmarks", "offline", "check-connection",
                      message="The Internet connection appears to be offline.",
                      retryable=True, canRetry=True, attempts=2,
                      pendingDirty=True, pendingDeletes=1, nextRetryIn=30)
        ok("注入 offline 失败返回成功", seeded.get("ok") is True, seeded)
        status = call("GET", "/sync/status")
        bm = (status.get("domains") or {}).get("bookmarks") or {}
        fail = bm.get("failure") or {}
        ok("offline failure 字段（kind/action/attempts/retryable/pending）",
           fail.get("kind") == "offline" and fail.get("action") == "check-connection"
           and fail.get("attempts") == 2 and fail.get("retryable") is True
           and fail.get("canRetry") is True and fail.get("pendingDirty") is False
           and fail.get("pendingDeletes") == 0
           and abs(float(fail.get("nextRetryAt") or 0) - (now + 30)) < 5,
           fail)
        ok("旧 status 键仍写 error 原文",
           (bm.get("status") or {}).get("error") ==
           "The Internet connection appears to be offline.", bm.get("status"))
        ok("failureCount 统计启用域的失败数", status.get("failureCount") == 1, status)
        ok("后台失败不伪造手动 lastError", status.get("lastError") == "", status)

        seed("history", "auth", "sign-in", message="Sync session expired — please sign in again.",
             retryable=False, canRetry=False)
        seed("whiteboard", "decrypt", "reauthorize", message="Sync key is unavailable.",
             retryable=False, canRetry=False)
        seed("reading_list", "server-update-required", "update-server",
             message="Server update required", retryable=False, canRetry=False)
        seed("agent_memory", "conflict", "resolve-conflict",
             message="A conflict needs a choice.", retryable=False, canRetry=False)
        status = call("GET", "/sync/status")
        ds = status.get("domains") or {}
        kinds = {d: ((ds.get(d) or {}).get("failure") or {}).get("kind")
                 for d in ("history", "whiteboard", "reading_list", "agent_memory")}
        ok("五种失败 kind/action 正确投影到桥",
           kinds == {"history": "auth", "whiteboard": "decrypt",
                     "reading_list": "server-update-required",
                     "agent_memory": "conflict"}
           and (ds["history"]["failure"] or {}).get("action") == "sign-in"
           and (ds["whiteboard"]["failure"] or {}).get("action") == "reauthorize"
           and (ds["reading_list"]["failure"] or {}).get("action") == "update-server"
           and (ds["agent_memory"]["failure"] or {}).get("action") == "resolve-conflict",
           kinds)
        ok("多域失败 failureCount=启用域数（history/whiteboard 默认关闭不计入）",
           status.get("failureCount") == 3, status)

        snap = call("GET", "/panel/snapshot?name=syncfailures")
        path = snap.get("path") or ""
        ok("syncfailures 快照产出 PNG 且尺寸有效",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(path) and os.path.getsize(path) > 1000, snap)

        snap2 = call("GET", "/panel/snapshot?name=unknown-panel")
        ok("未知快照名仍拒绝", "error" in snap2, snap2)

        r1 = call("POST", "/sync/retry", {})
        ok("/sync/retry 空 domain → invalid-query",
           r1.get("ok") is False and r1.get("code") == "invalid-query", r1)
        r2 = call("POST", "/sync/retry", {"domain": "not-a-domain"})
        ok("/sync/retry 非法 domain → invalid-domain",
           r2.get("ok") is False and r2.get("code") == "invalid-domain", r2)
        r3 = call("POST", "/sync/retry", {"domain": "bookmarks"})
        ok("/sync/retry 未登录 → not-signed-in（不误触发网络）",
           r3.get("ok") is False and r3.get("code") == "not-signed-in", r3)

        c1 = call("POST", "/sync/conflicts/resolve", {"id": "11111111-1111-4111-8111-111111111111",
                                                      "useLocal": True})
        ok("冲突解决失败返回 code 且保留错误提示",
           c1.get("ok") is False and c1.get("code") == "conflict-resolve-failed"
           and c1.get("error"), c1)
        status = call("GET", "/sync/status")
        ok("冲突失败错误进入 /sync/status",
           bool(status.get("lastConflictResolutionError")), status.get("lastConflictResolutionError"))

        cleared = call("POST", "/diag/sync-failure", {"action": "clear"})
        status = call("GET", "/sync/status")
        ok("清理后 failureCount=0、各域 failure=null、冲突错误清空",
           cleared.get("ok") is True and status.get("failureCount") == 0
           and all(((status.get("domains") or {}).get(d) or {}).get("failure") is None
                   for d in ("bookmarks", "history", "whiteboard"))
           and status.get("lastConflictResolutionError") == "", status)
    finally:
        try:
            call("POST", "/diag/sync-failure", {"action": "clear"})
        except Exception:
            pass

    passed = sum(1 for _, okv in checks if okv)
    print(f"\n{passed}/{len(checks)} checks passed")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
