#!/usr/bin/env python3
"""研究简报证据/时间/失败来源/回读 E2E（v0.9.34 W-05）。

覆盖：DEBUG 播种一条含可读/门控/超时来源 + 无引用/非法引用/不可用来源引用 + 未核验
引文的简报 → /research/briefs/state 的 evidence JSON、markdown 核查摘要/时间标注、
列表 coverage/readback；写后回读 ok；toexcerpts 仍只接受已验证引文；删除清理。
用法：python3 tests/research-evidence-e2e.py（run-targeted research-evidence）
前置：封闭实例；不访问网络/模型、不占前台。
"""
import json
import pathlib
import sys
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


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    seeded = call("POST", "/diag/research-brief", {})
    brief_id = seeded.get("id") or ""
    try:
        ok("播种证据简报成功且写后回读 ok",
           seeded.get("ok") is True and bool(brief_id) and seeded.get("readbackOK") is True,
           seeded)
        state = call("GET", f"/research/briefs/state?id={brief_id}")
        ev = state.get("evidence") or {}
        cov = ev.get("coverage") or {}
        ok("state.evidence coverage：来源/可读/门控/失败/跳过候选/搜索失败/唯一域名",
           cov.get("total") == 3 and cov.get("readable") == 1
           and cov.get("gated") == 1 and cov.get("failed") == 1
           and cov.get("skippedCandidates") == 4 and cov.get("searchFailureCount") == 2
           and cov.get("uniqueDomains") == 3 and cov.get("unverifiedQuotes") == 1,
           cov)
        claims = ev.get("claims") or []
        statuses = [c.get("status") for c in claims]
        ok("claims 状态真值：可读引用/不可用来源/无引用/非法引用",
           statuses == ["cited-readable", "cited-unavailable-source", "uncited",
                        "invalid-ref", "cited-unavailable-source"],
           statuses)
        ok("未核验引文逐条列出并指明来源",
           len(ev.get("quoteFindings") or []) == 1
           and ev["quoteFindings"][0].get("sourceID") == 1
           and ev["quoteFindings"][0].get("quote") == "made up quote",
           ev.get("quoteFindings"))
        ok("evidence 明确未做语义蕴含裁判",
           ev.get("semanticEntailmentChecked") is False)
        times = {t.get("sourceID"): t for t in ev.get("times") or []}
        ok("时间分开：发布纯日期 precision=day、更新带时区、实际抓取标记 true",
           times.get(1, {}).get("publishedPrecision") == "day"
           and times.get(1, {}).get("publishedRaw") == "2025-03-02"
           and times.get(1, {}).get("updatedRaw") == "2025-03-03 12:30 +0800"
           and times.get(1, {}).get("fetchedAtIsActual") is True
           and times.get(3, {}).get("fetchedAtIsActual") is True, times)
        md = state.get("markdown") or ""
        ok("渲染 brief.md：核查摘要/发布更新抓取时间/失败来源/未核验引文/无引用论断/机械证据声明",
           "Evidence summary" in md and "Published: 2025-03-02" in md
           and "Updated: 2025-03-03 12:30 +0800" in md and "Fetched:" in md
           and ("login wall" in md or "登录墙" in md)
           and ("timeout" in md or "超时" in md)
           and "made up quote" in md and "Uncited paragraph." in md
           and "Mechanical evidence" in md, md[:500])
        rb = state.get("readback") or {}
        ok("state.readback ok=true 且无 issues",
           rb.get("ok") is True and rb.get("issues") == [], rb)
        listing = call("GET", "/research/briefs")
        row = next((b for b in listing.get("briefs") or [] if b.get("id") == brief_id), {})
        ok("列表包含 coverage/readback 字段",
           row.get("readableSources") == 1 and row.get("gatedSources") == 1
           and row.get("failedSources") == 1 and row.get("uncitedClaims") == 1
           and row.get("skippedCandidates") == 4 and row.get("readbackOK") is True, row)
        # toexcerpts 只放入 verified quote（此夹具 1 条 verified）
        before = len((call("GET", "/excerpts").get("excerpts") or []))
        to_ex = call("POST", "/research/briefs/toexcerpts", {"id": brief_id})
        after_rows = call("GET", "/excerpts").get("excerpts") or []
        ok("toexcerpts 成功且不把未核验引文写入摘录",
           to_ex.get("ok") is True and to_ex.get("added", 0) <= 1
           and all("made up quote" not in json.dumps(e) for e in after_rows),
           (to_ex, len(after_rows) - before))
        bad_state = call("GET", "/research/briefs/state?id=not-a-uuid")
        ok("非法/未知 id 返回错误", "error" in bad_state, bad_state)
        snap = call("GET", "/panel/snapshot?name=researchbriefevidence")
        ok("researchbriefevidence 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and pathlib.Path(snap.get("path", "")).exists()
           and pathlib.Path(snap.get("path", "")).stat().st_size > 1000, snap)
    finally:
        if brief_id:
            try:
                call("POST", "/diag/research-brief", {"clearId": brief_id})
            except Exception:
                pass
    after_delete = call("GET", f"/research/briefs/state?id={brief_id}")
    ok("清理后简报不存在", "error" in after_delete, after_delete)

    passed = sum(1 for _, v in checks if v)
    print(f"\n{passed}/{len(checks)} checks passed")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
