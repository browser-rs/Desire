#!/usr/bin/env python3
"""压缩/归档连续性 + 成本诚实 E2E（v0.9.34 A-03/A-04）。

覆盖：/agent/context 压缩记录/归档/成本三态；/agent/archive preview（预算内 fit/超预算
行为）；fit 恢复/显式超预算确认/全恢复移除备注；归档用量账本压缩/恢复/清空不双计；
/agent/stats 与 /agent/messages 成本字段；contextcompaction 快照；错误码。
用法：python3 tests/context-continuity-e2e.py（run-targeted context-continuity）
前置：封闭实例；DEBUG 注入夹具（不调用模型/网络）。不占前台。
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


def seed(**kw):
    body = {"liveCount": 3, "liveChars": 1000, "archivedCount": 4,
            "archivedChars": 5000, "pricedModel": "priced-model",
            "unknownModel": "noprice-model", "includeSummaryNote": True}
    body.update(kw)
    return call("POST", "/diag/agent-context", body)


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    old_budget = call("GET", "/ai/context-budget")
    old_cost = call("GET", "/agent/cost-budget")
    try:
        call("POST", "/agent/new", {})
        cleared = call("POST", "/diag/agent-context", {"action": "clear"})
        ok("新建/清空会话成功", cleared.get("ok") is True, cleared)
        call("POST", "/ai/prices", {"models": {
            "priced-model": {"input": 2.0, "output": 8.0}}})
        pr = call("GET", "/ai/prices")
        priced = {p["model"]: p for p in pr.get("prices") or []}.get("priced-model") or {}
        ok("/ai/prices 写入自定义价且带 source=custom",
           priced.get("source") == "custom" and priced.get("known") is True, priced)
        call("POST", "/ai/context-budget", {"chars": 20000})
        call("POST", "/agent/cost-budget", {"daily": 5.0})
        seeded = seed()
        ctx = (seeded.get("context") or call("GET", "/agent/context"))
        ok("播种后 /agent/context：lastCompaction 元数据完整、归档 4 条",
           ctx.get("ok") is True and (ctx.get("lastCompaction") or {}).get("trigger") == "auto"
           and (ctx.get("lastCompaction") or {}).get("droppedCount") == 4
           and (ctx.get("lastCompaction") or {}).get("keptCount") == 4
           and (ctx.get("archive") or {}).get("count") == 4
           and ctx.get("effectiveContextBudget") == 20000, ctx)
        ok("/agent/context 不含消息正文（LLLL/AAAA）",
           "LLLL" not in json.dumps(ctx) and "AAAA" not in json.dumps(ctx))
        cost = ctx.get("cost") or {}
        ok("成本三态：live 有未定价模型 + 归档已定价 → partial，不伪造总额",
           cost.get("costState") == "partial" and cost.get("totalUSD") is None
           and (cost.get("knownUSD") or 0) > 0
           and cost.get("unpricedTokens") == 1100
           and cost.get("unpricedCalls") == 1
           and cost.get("unpricedModels") == ["noprice-model"], cost)

        breakdown = call("GET", "/agent/cost-breakdown")
        bd_groups = breakdown.get("groups") or []
        archived_groups = [g for g in bd_groups if g.get("category") == "archived"]
        main_groups = [g for g in bd_groups if g.get("category") == "main"]
        ok("成本明细：归档账本独立成 archived 组，live 主组与合计含账本",
           len(archived_groups) == 1
           and archived_groups[0].get("model") == "priced-model"
           and archived_groups[0].get("promptTokens") == 4000
           and archived_groups[0].get("completionTokens") == 400
           and archived_groups[0].get("usd") is not None
           and any(g.get("model") == "noprice-model" and g.get("usd") is None for g in main_groups)
           and breakdown.get("totalTokens") == 5500
           and breakdown.get("hasUnpriced") is True
           and (breakdown.get("knownUSD") or 0) > 0, breakdown)

        archive = call("GET", "/agent/archive")
        preview = archive.get("preview") or {}
        ok("/agent/archive 带 fit 预览：装得下 3 条、为预算省略 1 条、保留摘要备注",
           archive.get("count") == 4 and preview.get("fitsBudget") is True
           and preview.get("restoredCount") == 3
           and preview.get("remaining") == 1
           and preview.get("omittedForBudget") == 1
           and preview.get("summaryNoteWillBeRemoved") is False
           and len(preview.get("selectedIDs") or []) == 3, preview)

        stats_before = call("GET", "/agent/stats")
        ok("/agent/stats 计入归档账本：totalTokens/stats costState 正确",
           stats_before.get("totalTokens") == 5500
           and stats_before.get("costState") == "partial"
           and (stats_before.get("knownUSD") or 0) > 0
           and "noprice-model" in (stats_before.get("unpricedModels") or []),
           {k: stats_before.get(k) for k in ("totalTokens", "costState", "knownUSD", "unpricedModels")})
        msgs = call("GET", "/agent/messages")
        ok("/agent/messages 顶层 cost 与未启用预算标志",
           (msgs.get("cost") or {}).get("costState") == "partial"
           and isinstance(msgs.get("costBudgetUnenforced"), bool), msgs.get("cost"))

        # 默认 fit 恢复
        restored = call("POST", "/agent/archive/restore", {})
        ok("默认恢复：fit 3 条、剩余 1 条、未移除备注、fitsBudget 正确",
           restored.get("ok") is True and restored.get("restoredCount") == 3
           and restored.get("remaining") == 1 and restored.get("omittedForBudget") == 1
           and restored.get("fitsBudget") is True
           and restored.get("removedSummaryNote") is False
           and restored.get("archiveRemoved") is False, restored)
        ctx2 = call("GET", "/agent/context")
        stats_mid = call("GET", "/agent/stats")
        ok("恢复后：归档剩 1 条、压缩记录仍在、用量不丢不双计",
           (ctx2.get("archive") or {}).get("count") == 1
           and (ctx2.get("lastCompaction") or {}).get("droppedCount") == 4
           and stats_mid.get("totalTokens") == 5500
           and (ctx2.get("cost") or {}).get("costState") == "partial"
           and (ctx2.get("cost") or {}).get("knownUSD")
               == (ctx.get("cost") or {}).get("knownUSD"), (ctx2.get("cost"), stats_mid.get("totalTokens")))
        ok("恢复后不再残留压缩摘要备注或已恢复归档条目",
           (ctx2.get("archive") or {}).get("count") == 1
           and (ctx2.get("compactedUsageEntries") or 0) <= 1, ctx2)

        # 剩余 1 条超预算（在当前 live 上装不下）→ 需显式确认
        over = call("POST", "/agent/archive/restore", {"mode": "all"})
        ok("全量恢复装不下 → restore-over-budget（不静默超预算）",
           over.get("ok") is False and over.get("code") == "restore-over-budget", over)
        bad_ids = call("POST", "/agent/archive/restore",
                       {"ids": ["11111111-1111-4111-8111-111111111111"]})
        ok("不存在 IDs → stale-selection",
           bad_ids.get("ok") is False and bad_ids.get("code") == "stale-selection", bad_ids)
        bad_uuid = call("POST", "/agent/archive/restore", {"ids": ["not-a-uuid"]})
        ok("非法 UUID → invalid-query",
           bad_uuid.get("ok") is False and bad_uuid.get("code") == "invalid-query", bad_uuid)
        bad_mode = call("POST", "/agent/archive/restore", {"mode": "weird"})
        ok("非法 mode → invalid-query",
           bad_mode.get("ok") is False and bad_mode.get("code") == "invalid-query", bad_mode)

        forced = call("POST", "/agent/archive/restore",
                      {"mode": "all", "allowOverBudget": True})
        ok("显式 allowOverBudget 全恢复：剩 0、移除压缩备注、归档文件删除",
           forced.get("ok") is True and forced.get("restoredCount") == 1
           and forced.get("remaining") == 0 and forced.get("fitsBudget") is False
           and forced.get("removedSummaryNote") is True
           and forced.get("archiveRemoved") is True, forced)
        ctx3 = call("GET", "/agent/context")
        stats_after = call("GET", "/agent/stats")
        breakdown_after = call("GET", "/agent/cost-breakdown")
        bd_after_groups = breakdown_after.get("groups") or []
        ok("全恢复后成本明细：archived 组消失，live 组恢复计价，合计仍 5500",
           all(g.get("category") != "archived" for g in bd_after_groups)
           and any(g.get("model") == "priced-model" for g in bd_after_groups)
           and breakdown_after.get("totalTokens") == 5500
           and (breakdown_after.get("knownUSD") or 0)
               == (breakdown.get("knownUSD") or 0), breakdown_after)

        ok("全恢复后：归档 0、用量仍 5500、knownUSD 不变、无账本残留",
           (ctx3.get("archive") or {}).get("count") == 0
           and stats_after.get("totalTokens") == 5500
           and (ctx3.get("cost") or {}).get("knownUSD")
               == (ctx.get("cost") or {}).get("knownUSD")
           and (ctx3.get("compactedUsageEntries") or 0) == 0, (ctx3, stats_after.get("totalTokens")))

        empty = call("POST", "/agent/archive/restore", {})
        ok("无归档时恢复 → archive-empty",
           empty.get("ok") is False and empty.get("code") == "archive-empty", empty)

        # 清空归档：已发生用量仍保留
        seed(archivedCount=2, archivedChars=300, liveCount=2, liveChars=100,
             includeSummaryNote=False)
        ctx_c0 = call("GET", "/agent/context")
        cleared_archive = call("POST", "/agent/archive/clear", {})
        ctx_c1 = call("GET", "/agent/context")
        stats_c1 = call("GET", "/agent/stats")
        ok("清空归档：clearedCount=2，账本用量不回退（knownUSD 不变、成本仍 partial）",
           cleared_archive.get("ok") is True and cleared_archive.get("clearedCount") == 2
           and (ctx_c1.get("archive") or {}).get("count") == 0
           and (ctx_c1.get("cost") or {}).get("knownUSD")
               == (ctx_c0.get("cost") or {}).get("knownUSD")
           and stats_c1.get("totalTokens") == 3300
           and (ctx_c1.get("compactedUsageEntries") or 0) >= 1,
           (cleared_archive, ctx_c1.get("cost"), stats_c1.get("totalTokens")))
        no_archive = call("POST", "/agent/archive/clear", {})
        ok("无归档时清空 → archive-empty",
           no_archive.get("ok") is False and no_archive.get("code") == "archive-empty", no_archive)

        snap = call("GET", "/panel/snapshot?name=contextcompaction")
        ok("contextcompaction 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", "")) and os.path.getsize(snap.get("path", "")) > 1000,
           snap)
        snap2 = call("GET", "/panel/snapshot?name=archiverestore")
        ok("archiverestore 快照产出 PNG",
           snap2.get("width", 0) > 100 and os.path.exists(snap2.get("path", ""))
           and os.path.getsize(snap2.get("path", "")) > 1000, snap2)
    finally:
        try:
            call("POST", "/diag/agent-context", {"action": "clear"})
            call("POST", "/ai/prices", {"remove": ["priced-model"]})
            old_chars = old_budget.get("chars")
            call("POST", "/ai/context-budget", {"chars": old_chars})
            if old_cost.get("dailyLimit") is not None:
                call("POST", "/agent/cost-budget", {
                    "daily": old_cost.get("dailyLimit", 0),
                    "monthly": old_cost.get("monthlyLimit", 0),
                    "enforce": old_cost.get("enforce", False)})
        except Exception:
            pass

    passed = sum(1 for _, v in checks if v)
    print(f"\n{passed}/{len(checks)} checks passed")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
