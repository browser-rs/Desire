#!/usr/bin/env python3
"""每日运营循环确定性编排 E2E（v0.9.35 W-08）。

覆盖：GET/POST /promotion/loop*；查询已配置来源扫描、query-missing 跳过；
竞品首次 changed/复跑 noChange；归因未登录 skipped；待办汇总；同 dayKey 幂等跳过、
force 重跑去重；状态原子落盘/.bak 且不存页面文本；部分失败 partial + 通知一次；
builtin 调度（无模型）；不选标签/不发布/不回复；operationsloop 快照。
用法：python3 tests/operations-loop-e2e.py（run-targeted operations-loop）
前置：封闭实例。不占前台、不联网。
"""
import html
import http.server
import json
import os
import pathlib
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"), flush=True)


def call(method, path, body=None, timeout=180):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def tab_state():
    st = call("GET", "/state")
    return [(t.get("title"), t.get("url")) for t in st.get("tabs") or []], st.get("selected", -1)


class Fixture(http.server.BaseHTTPRequestHandler):
    competitor_text = "Competitor v1"
    searches = 0

    def log_message(self, *args):
        pass

    def do_GET(self):
        parsed = urllib.parse.urlsplit(self.path)
        qs = urllib.parse.parse_qs(parsed.query)
        if parsed.path in ("/search", "/search-noquery"):
            Fixture.searches += 1
            query = qs.get("q", ["loopkeyword"])[0]
            link = f"http://127.0.0.1:{self.server.server_port}/hit?q={urllib.parse.quote(query)}"
            payload = (f'<!doctype html><title>{html.escape(query)} search</title>'
                       f'<a href="{html.escape(link)}">{html.escape(query)} result</a>').encode()
        elif parsed.path == "/competitor":
            payload = (f'<!doctype html><title>Competitor</title><div id="c">'
                       f'{html.escape(Fixture.competitor_text)}</div><p>Price: 19</p>').encode()
        elif parsed.path == "/empty":
            payload = b'<!doctype html><title>Empty</title><body></body>'
        else:
            payload = b'<!doctype html><title>Loop Fixture</title>'
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


def step_by_name(run, name):
    return next((s for s in (run or {}).get("steps") or [] if s.get("targetName") == name), None)


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    data_dir = startup.get("dataDir") or instance_data_dir() or ""
    if startup.get("prefs") != "isolated" or not data_dir:
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = f"http://127.0.0.1:{server.server_port}"
    suffix = uuid.uuid4().hex[:8]
    created_mentions = []
    created_competitors = []
    disabled_mentions = []
    baseline = {i.get("id") for i in call("GET", "/promotion/state").get("interactions", [])}
    baseline_tabs, baseline_selected = tab_state()
    state_path = pathlib.Path(data_dir) / "operations" / "loop-state.json"
    state_existed = state_path.exists()
    saved_state = state_path.read_bytes() if state_existed else None
    keyword = "loopkw" + suffix
    search_name = "loop-search-" + suffix
    noquery_name = "loop-noquery-" + suffix
    competitor_name = "loop-comp-" + suffix
    fail_competitor_name = "loop-fail-" + suffix
    try:
        for s in call("GET", "/promotion/mentions/sources").get("sources") or []:
            if s.get("enabled"):
                disabled_mentions.append(s["id"])
                call("POST", "/promotion/mentions/source", {"action": "toggle", "id": s["id"], "enabled": False})
        added = call("POST", "/promotion/mentions/source", {
            "action": "add", "name": search_name, "platform": "Web",
            "searchURL": origin + "/search?q={query}", "query": keyword})
        if added.get("id"):
            created_mentions.append(added["id"])
        added_noq = call("POST", "/promotion/mentions/source", {
            "action": "add", "name": noquery_name, "platform": "Web",
            "searchURL": origin + "/search-noquery?q={query}"})
        if added_noq.get("id"):
            created_mentions.append(added_noq["id"])
        comp = call("POST", "/promotion/competitor/source", {
            "action": "add", "name": competitor_name, "url": origin + "/competitor"})
        if comp.get("id"):
            created_competitors.append(comp["id"])
        ok("配置查询提及源、无 query 源与竞品源",
           bool(added.get("id")) and bool(added_noq.get("id")) and bool(comp.get("id")),
           (added, added_noq, comp))

        initial = call("GET", "/promotion/loop")
        ok("GET /promotion/loop 返回调度/运行状态字段",
           "scheduled" in initial and "lastRun" in initial and "dayKey" in initial, initial)

        first = call("POST", "/promotion/loop/run", {"force": False})
        run1 = first.get("run") or {}
        s_search = step_by_name(run1, search_name)
        s_noquery = step_by_name(run1, noquery_name)
        s_comp = step_by_name(run1, competitor_name)
        s_attr = next((s for s in run1.get("steps") or [] if s.get("kind") == "attributionDelta"), None)
        s_todo = next((s for s in run1.get("steps") or [] if s.get("kind") == "todoCollect"), None)
        ok("首次循环完成：提及 changed、无 query skipped(query-missing)、竞品 changed、归因未登录 skipped、待办 done",
           first.get("ok") is True and run1.get("status") == "completed"
           and s_search and s_search.get("status") == "changed" and (s_search.get("counts") or {}).get("added", 0) >= 1
           and s_noquery and s_noquery.get("status") == "skipped" and s_noquery.get("code") == "query-missing"
           and s_comp and s_comp.get("status") == "changed"
           and s_attr and s_attr.get("status") == "skipped" and s_attr.get("code") == "not-signed-in"
           and s_todo and s_todo.get("status") == "done", run1)
        ok("首次运行有变化 → 通知一次", run1.get("notificationDelivered") is True, run1)
        ok("运行状态原子落盘且含 .bak 备份（多次写入后）",
           state_path.is_file() and state_path.with_suffix(".json.bak").is_file(),
           str(state_path))
        if state_path.is_file():
            raw_state = state_path.read_text(encoding="utf-8", errors="replace")
            ok("状态文件不含页面文本/关键词（仅 ID/状态/码/计数/时间）",
               keyword not in raw_state and "Competitor v1" not in raw_state
               and "Competitor v2" not in raw_state, raw_state[:240])
        st = call("GET", "/promotion/state")
        new_interactions = [i for i in st.get("interactions") or [] if i.get("id") not in baseline]
        ok("扫描登记互动且均为 pending（不自动回复/发布）",
           len(new_interactions) >= 1
           and all(i.get("status") == "pending" for i in new_interactions)
           and not any(p.get("status") == "published" and p.get("id") in baseline for p in st.get("posts") or []),
           [(i.get("status"), i.get("author")) for i in new_interactions])
        after_tabs, after_selected = tab_state()
        ok("后台循环不选标签、不残留临时标签",
           after_tabs == baseline_tabs and after_selected == baseline_selected,
           (baseline_tabs, after_tabs, baseline_selected, after_selected))
        interaction_count = len(st.get("interactions") or [])
        searches_after_first = Fixture.searches

        second = call("POST", "/promotion/loop/run", {"force": False})
        run2 = second.get("run") or {}
        s_search2 = step_by_name(run2, search_name)
        s_comp2 = step_by_name(run2, competitor_name)
        st2 = call("GET", "/promotion/state")
        ok("同 dayKey 复跑跳过已完成步骤，不重复扫描/登记/通知",
           run2.get("status") == "completed"
           and s_search2 and s_search2.get("status") == "skipped"
           and s_search2.get("code") == "already-completed-today"
           and s_comp2 and s_comp2.get("status") == "skipped"
           and s_comp2.get("code") == "already-completed-today"
           and Fixture.searches == searches_after_first
           and len(st2.get("interactions") or []) == interaction_count
           and run2.get("notificationDelivered") is False, (run2, Fixture.searches))

        Fixture.competitor_text = "Competitor v2 changed offer"
        forced = call("POST", "/promotion/loop/run", {"force": True})
        run3 = forced.get("run") or {}
        s_search3 = step_by_name(run3, search_name)
        s_comp3 = step_by_name(run3, competitor_name)
        st3 = call("GET", "/promotion/state")
        ok("force 重跑：提及重扫但幂等去重（done/added=0），竞品检测变化，互动不重复",
           run3.get("status") == "completed" and Fixture.searches > searches_after_first
           and s_search3 and s_search3.get("status") == "done"
           and (s_search3.get("counts") or {}).get("added") == 0
           and s_comp3 and s_comp3.get("status") == "changed"
           and len(st3.get("interactions") or []) == interaction_count
           and run3.get("notificationDelivered") is True, run3)

        failing = call("POST", "/promotion/competitor/source", {
            "action": "add", "name": fail_competitor_name, "url": origin + "/empty"})
        if failing.get("id"):
            created_competitors.append(failing["id"])
        partial = call("POST", "/promotion/loop/run", {"force": True})
        run4 = partial.get("run") or {}
        s_fail = step_by_name(run4, fail_competitor_name)
        ok("单步失败不阻塞其余步骤 → partial + 失败码 + 通知含失败步骤",
           run4.get("status") == "partial" and run4.get("notificationDelivered") is True
           and s_fail and s_fail.get("status") == "failed" and s_fail.get("code") == "step-failed"
           and any(s.get("status") == "done" for s in run4.get("steps") or []), run4)

        # 校验落盘的 lastRun 与 GET 一致
        loop_state = call("GET", "/promotion/loop")
        ok("GET /promotion/loop 的 lastRun 为最近一次 run",
           ((loop_state.get("lastRun") or {}).get("id") == run4.get("id")), loop_state)

        sched = call("POST", "/promotion/review", {"kind": "operationsLoop", "action": "schedule"})
        ok("每日循环可注册为确定性 builtin 任务（无模型）",
           sched.get("ok") is True and sched.get("scheduled") is True
           and bool(sched.get("task")) and bool(sched.get("recurrence")), sched)
        unsched = call("POST", "/promotion/review", {"kind": "operationsLoop", "action": "remove"})
        ok("取消调度成功", unsched.get("ok") is True and unsched.get("scheduled") is False, unsched)

        snap = call("GET", "/panel/snapshot?name=operationsloop")
        ok("operationsloop 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", "")) and os.path.getsize(snap.get("path", "")) > 1000,
           snap)
    finally:
        for sid in created_mentions:
            try:
                call("POST", "/promotion/mentions/source", {"action": "remove", "id": sid})
            except Exception:
                pass
        for sid in disabled_mentions:
            try:
                call("POST", "/promotion/mentions/source", {"action": "toggle", "id": sid, "enabled": True})
            except Exception:
                pass
        for sid in created_competitors:
            try:
                call("POST", "/promotion/competitor/source", {"action": "remove", "id": sid})
            except Exception:
                pass
        try:
            st = call("GET", "/promotion/state")
            for item in st.get("interactions") or []:
                if item.get("id") not in baseline:
                    call("POST", "/promotion/interaction/remove", {"id": item["id"]})
        except Exception:
            pass
        try:
            if not state_existed:
                state_path.unlink(missing_ok=True)
                state_path.with_suffix(".json.bak").unlink(missing_ok=True)
            elif saved_state is not None:
                state_path.write_bytes(saved_state)
                state_path.with_suffix(".json.bak").unlink(missing_ok=True)
            call("POST", "/promotion/review", {"kind": "operationsLoop", "action": "remove"})
        except Exception:
            pass
        server.shutdown()
        server.server_close()

    passed = sum(1 for _, v in checks if v)
    print(f"\n{passed}/{len(checks)} checks passed")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
