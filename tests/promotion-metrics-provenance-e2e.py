#!/usr/bin/env python3
"""运营指标来源/窗口/缺失值 E2E（v0.9.36 P-07）。

覆盖：手工记录来源/窗口/观测时间与增长可比性；缺失显示为缺失不是 0；
跨来源/窗口不同不可比；CSV/TSV 导入 dry-run/apply 与来源列、跳过统计；
口径与覆盖桥、报告章节、快照。
用法：python3 tests/promotion-metrics-provenance-e2e.py（run-targeted promotion-metrics-provenance）
前置：封闭实例。不占前台、不联网。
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
          + ("" if cond or not detail else f" — {str(detail)[:360]}"), flush=True)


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
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    tag = f"p07-{int(time.time())}"
    posts = []
    try:
        created = call("POST", "/promotion/post", {
            "platform": "X", "title": f"Metric provenance {tag}",
            "body": "local fixture", "status": "published",
            "url": f"https://example.com/{tag}/a"})
        post_id = created.get("id")
        posts.append(post_id)
        ok("创建已发布帖子", bool(post_id) and created.get("ok") is True, created)
        if not post_id:
            return 1

        first = call("POST", "/promotion/metrics", {
            "idOrURL": post_id, "views": 100, "likes": 0,
            "sourceKind": "manual", "sourceLabel": "dashboard",
            "observedAt": "2026-12-17T00:00:00Z",
            "windowStart": "2026-12-10T00:00:00Z",
            "windowEnd": "2026-12-16T00:00:00Z", "note": "first"})
        p1 = first.get("post") or {}
        prov1 = p1.get("metricsProvenance") or {}
        ok("手工指标记录来源/窗口/观测时间，0 值保留、缺失字段不伪造",
           first.get("ok") is True and prov1.get("sourceKind") == "manual"
           and prov1.get("sourceDisplay") == "manual"
           and prov1.get("sourceLabel") == "dashboard"
           and prov1.get("windowStart") is not None and prov1.get("windowEnd") is not None
           and p1.get("metrics", {}).get("likes") == 0
           and "views" in (p1.get("metrics") or {})
           and "comments" not in (p1.get("metrics") or {})
           and p1.get("viewsGrowthComparison") is None, first)

        second = call("POST", "/promotion/metrics", {
            "idOrURL": post_id, "views": 160,
            "sourceKind": "manual", "sourceLabel": "dashboard",
            "observedAt": "2026-12-18T00:00:00Z",
            "windowStart": "2026-12-10T00:00:00Z",
            "windowEnd": "2026-12-16T00:00:00Z"})
        p2 = second.get("post") or {}
        growth = p2.get("viewsGrowthComparison") or {}
        ok("同源同窗口且观测时间前进 → 增长可比 delta 60",
           second.get("ok") is True and growth.get("comparable") is True
           and growth.get("delta") == 60 and growth.get("warnings") == []
           and p2.get("viewsGrowth") == 60
           and len(p2.get("metricHistory") or []) == 2, growth)

        cross = call("POST", "/promotion/metrics", {
            "idOrURL": post_id, "views": 170,
            "sourceKind": "csv", "observedAt": "2026-12-19T00:00:00Z",
            "windowStart": "2026-12-10T00:00:00Z",
            "windowEnd": "2026-12-16T00:00:00Z"})
        pg = (cross.get("post") or {}).get("viewsGrowthComparison") or {}
        ok("跨来源快照不可比（source-mismatch）",
           cross.get("ok") is True and pg.get("comparable") is False
           and pg.get("reason") == "source-mismatch"
           and (cross.get("post") or {}).get("metricsProvenance", {}).get("sourceKind") == "csv",
           pg)

        bad_source = call("POST", "/promotion/metrics", {
            "idOrURL": post_id, "views": 1, "sourceKind": "guess"})
        bad_date = call("POST", "/promotion/metrics", {
            "idOrURL": post_id, "views": 1, "observedAt": "not-a-date"})
        half = call("POST", "/promotion/metrics", {
            "idOrURL": post_id, "views": 1, "windowStart": "2026-12-10"})
        inverted = call("POST", "/promotion/metrics", {
            "idOrURL": post_id, "views": 1,
            "windowStart": "2026-12-18", "windowEnd": "2026-12-10"})
        ok("非法来源/日期/半窗口/倒置窗口返回稳定错误码",
           bad_source.get("code") == "unsupported-source"
           and bad_date.get("code") == "invalid-date"
           and half.get("code") == "invalid-input"
           and inverted.get("code") == "window-inverted",
           (bad_source, bad_date, half, inverted))

        created2 = call("POST", "/promotion/post", {
            "platform": "小红书", "title": f"Metric missing {tag}",
            "body": "local fixture", "status": "published",
            "url": f"https://example.com/{tag}/b"})
        post2 = created2.get("id")
        posts.append(post2)
        missing = call("POST", "/promotion/metrics", {
            "idOrURL": post2, "likes": 0,
            "sourceKind": "manual", "observedAt": "2026-12-18T00:00:00Z",
            "windowStart": "2026-12-10", "windowEnd": "2026-12-16"})
        m2 = missing.get("post") or {}
        ok("缺失 views 不写成 0，likes=0 保留为真实零",
           missing.get("ok") is True
           and m2.get("metrics", {}).get("likes") == 0
           and "views" not in (m2.get("metrics") or {})
           and m2.get("metricsProvenance", {}).get("windowStart") is not None,
           missing)

        csv_text = (
            "url,title,views,likes,comments,date,source kind,source label,"
            "observed at,window start,window end,note\n"
            f"https://example.com/{tag}/b,unused,321,0,,2026-12-18,csv,平台导出,"
            "2026-12-18,2026-12-11,2026-12-18,weekly export\n"
            "https://example.com/no-such-post,ignored,10,1,1,2026-12-18,csv,,"
            "2026-12-18,,,\n"
        )
        dry = call("POST", "/promotion/metrics/import", {
            "text": csv_text, "apply": False})
        preview = (dry.get("preview") or [])
        ok("CSV 导入 dry-run：匹配/未匹配/来源窗口预览，不写库",
           dry.get("ok") is True and dry.get("applied") is False
           and dry.get("rows") == 2 and dry.get("matched") == 1
           and dry.get("unmatched") == 1 and dry.get("skipped") == 0
           and len(preview) == 2
           and (preview[0].get("provenance") or {}).get("sourceKind") == "csv"
           and (preview[0].get("provenance") or {}).get("windowStart") is not None
           and preview[0].get("matchedPostID") == post2,
           dry)
        state_before = call("GET", "/promotion/state")
        p2_before = next((p for p in state_before.get("posts") or []
                          if p.get("id") == post2), {})
        ok("dry-run 后帖子指标未变",
           "views" not in (p2_before.get("metrics") or {}),
           p2_before.get("metrics"))

        applied = call("POST", "/promotion/metrics/import", {
            "text": csv_text, "apply": True})
        ok("CSV 导入 apply：命中 1 行、跳过未匹配",
           applied.get("ok") is True and applied.get("applied") is True
           and applied.get("imported") == 1 and applied.get("unmatched") == 1
           and applied.get("skipped", 0) >= 1, applied)
        state_after = call("GET", "/promotion/state")
        p2_after = next((p for p in state_after.get("posts") or []
                         if p.get("id") == post2), {})
        ok("导入后帖子更新为 csv 来源 + 321 浏览 + 窗口",
           p2_after.get("metrics", {}).get("views") == 321
           and p2_after.get("metrics", {}).get("likes") == 0
           and (p2_after.get("metricsProvenance") or {}).get("sourceKind") == "csv"
           and (p2_after.get("metricsProvenance") or {}).get("windowStart") is not None,
           p2_after.get("metricsProvenance"))

        bad_csv = call("POST", "/promotion/metrics/import", {
            "text": "url,views,source kind,window start,window end\n"
                    "https://example.com/x,10,guess,,\n"
                    "https://example.com/y,20,csv,2026-12-18,2026-12-11\n",
            "apply": True})
        ok("CSV 坏行整行跳过并报告错误，不导入",
           bad_csv.get("ok") is True and bad_csv.get("imported") == 0
           and bad_csv.get("skipped") == 2
           and any("unsupported-source" in e for e in bad_csv.get("errors") or [])
           and any("window-inverted" in e for e in bad_csv.get("errors") or []),
           bad_csv)

        coverage = call("GET", "/promotion/metrics/coverage?periodDays=30")
        cov = coverage.get("coverage") or {}
        ok("覆盖率桥输出 measured/missing/zero/legacy/sources/windowed",
           coverage.get("ok") is True and cov.get("total", 0) >= 2
           and (cov.get("views") or {}).get("measured", 0) >= 2
           and "sources" in (cov.get("views") or {})
           and "windowed" in (cov.get("views") or {})
           and "missing" in (cov.get("likes") or {}), coverage)

        report = call("GET", "/promotion/report?periodDays=30").get("markdown") or ""
        ok("运营报告含指标口径与覆盖章节及来源标注",
           "## 指标口径与覆盖" in report and "已测 " in report
           and "来源 " in report and f"Metric provenance {tag}" in report
           and "（来源 " in report, report[-800:])

        snap = call("GET", "/panel/snapshot?name=metricprovenance")
        ok("metricprovenance 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", ""))
           and os.path.getsize(snap.get("path", "")) > 1000, snap)
    finally:
        for ident in posts:
            if ident:
                try:
                    call("POST", "/promotion/post/remove", {"id": ident})
                except Exception:
                    pass
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
