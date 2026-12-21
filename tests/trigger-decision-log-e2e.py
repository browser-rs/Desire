#!/usr/bin/env python3
"""触发决策日志与 webhook runId 关联 E2E（v0.9.46 W-18）。

覆盖：条件未命中、webhook 触发 fired+runId、节流 throttled、禁用深链 disabled、
文件夹不可读 ignored、工作流 webhook 202 runId 与运行记录 id 对应、过滤/limit、
脱敏（body/token 不落日志）、clear 范围/confirm、持久化文件、快照 triggerdecisions；
临时任务/工作流/页面服务全部清理。不占前台。
用法：python3 tests/trigger-decision-log-e2e.py（run-targeted trigger-decision-log）
前置：封闭实例（run-targeted 起）。
"""
import http.server
import json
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
WF_PAGE = """<!doctype html><html><head><meta charset="utf-8"><title>Trigger WF Fixture</title></head>
<body><div id="ok">ok</div></body></html>"""


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:600]}"), flush=True)


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def post_raw(url, body_text, headers=None):
    req = urllib.request.Request(url, data=body_text.encode(), method="POST",
                                 headers={"Content-Type": "application/json", **(headers or {})})
    try:
        with opener.open(req, timeout=20) as resp:
            raw = resp.read().decode()
            return resp.status, json.loads(raw) if raw else {}
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
        try:
            return exc.code, json.loads(raw) if raw else {}
        except Exception:
            return exc.code, {"raw": raw[:120]}


class Page(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        body = WF_PAGE.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def decisions(**query):
    qs = urllib.parse.urlencode({k: v for k, v in query.items() if v is not None})
    return call("GET", "/agent/tasks/triggers/decisions" + ("?" + qs if qs else ""))


def screen_locked():
    try:
        return (call("GET", "/state", timeout=5).get("focus") or {}).get("from") == "com.apple.loginwindow"
    except Exception:
        return True


def wait_decision(pred, timeout=12):
    deadline = time.time() + timeout
    last = {}
    while time.time() < deadline:
        last = decisions(limit=200)
        if pred(last):
            return last
        time.sleep(0.25)
    return last


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    tag = uuid.uuid4().hex[:6]
    page_server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Page)
    threading.Thread(target=page_server.serve_forever, daemon=True).start()
    page_url = f"http://127.0.0.1:{page_server.server_port}/wf"
    names = {
        "webhook": f"trg-wh-{tag}",
        "disabled": f"trg-dl-{tag}",
        "folder": f"trg-folder-{tag}",
    }
    wf_id = ""
    created_wf = False
    try:
        clear = call("POST", "/agent/tasks/triggers/decisions/clear", {"confirm": True})
        ok("清理起始日志", clear.get("ok") is True, clear)
        ok("clear 缺 confirm 拒绝",
           call("POST", "/agent/tasks/triggers/decisions/clear", {}).get("code")
           == "confirm-required")
        ok("非法查询参数拒绝",
           decisions(limit=0).get("code") == "invalid-input"
           and decisions(surface="bogus").get("code") == "invalid-input")
        ok("初始日志为空", len(decisions().get("entries") or []) == 0)

        # ---- 条件未命中 + 合法 webhook 触发 + 节流 ----
        conditions = [{"path": "event", "op": "equals", "value": "deploy"}]
        created = call("POST", "/agent/tasks/create", {
            "name": names["webhook"], "prompt": "W18 trigger", "hour": 9, "minute": 0,
            "trigger": {"kind": "webhook", "minIntervalSeconds": 600,
                        "conditions": conditions}})
        ok("创建带条件 webhook 任务", created.get("ok") is True, created)
        row = {}
        deadline = time.time() + 10
        while time.time() < deadline:
            rows = call("GET", "/agent/tasks/triggers").get("triggers") or []
            row = next((r for r in rows if r.get("name") == names["webhook"]), {})
            if row.get("webhookURL"):
                break
            time.sleep(0.2)
        url = row.get("webhookURL") or ""
        ok("任务 webhook URL 可用", bool(url), row)

        sentinel = f"W18-SECRET-BODY-{tag}"
        status, body = post_raw(url, json.dumps({"event": "other", "secret": sentinel}))
        ok("条件未命中 200 fired=false",
           status == 200 and body.get("fired") is False
           and body.get("reason") == "conditions-unmet", (status, body))
        unmet_doc = wait_decision(lambda d: any(
            e.get("targetName") == names["webhook"] and e.get("outcome") == "conditions-unmet"
            for e in d.get("entries") or []))
        unmet_entry = next((e for e in unmet_doc.get("entries") or []
                            if e.get("targetName") == names["webhook"]
                            and e.get("outcome") == "conditions-unmet"), {})
        task_id = unmet_entry.get("targetID") or ""
        by_task = decisions(taskID=task_id) if task_id else {}
        ok("记录 conditions-unmet（webhook/无 runId）",
           bool(task_id) and any(e.get("outcome") == "conditions-unmet"
               and e.get("reasonCode") == "conditions-unmet"
               and e.get("source") == "webhook" and e.get("runID") is None
               for e in by_task.get("entries") or []), unmet_entry or unmet_doc)

        status, body = post_raw(url, json.dumps({"event": "deploy", "secret": sentinel}))
        run_id = body.get("runId") or ""
        ok("合法 webhook 200 fired=true 带 runId",
           status == 200 and body.get("fired") is True and bool(run_id), (status, body))
        fired_doc = wait_decision(lambda d: any(
            e.get("outcome") == "fired" and e.get("runID") == run_id
            for e in d.get("entries") or []))
        fired_entry = next((e for e in fired_doc.get("entries") or []
                            if e.get("runID") == run_id), {})
        ok("日志记录 fired + runId + 目标名",
           fired_entry.get("outcome") == "fired"
           and fired_entry.get("reasonCode") == "fired"
           and fired_entry.get("targetID") == task_id
           and fired_entry.get("targetName") == names["webhook"],
           fired_entry)
        # 锁屏时 deliver 会 defer（不建运行记录）；仅非锁屏验证运行历史同 id。
        if screen_locked():
            print("－ 任务运行历史 runId 校验（锁屏：投递顺延不创建运行记录）")
        else:
            runs = call("GET", f"/agent/tasks/runs?name={urllib.parse.quote(names['webhook'])}&limit=10").get("runs") or []
            ok("任务运行历史存在同一 runId",
               any((r.get("id") or r.get("runID") or "") == run_id for r in runs),
               [(r.get("id"), r.get("runID")) for r in runs[:3]])

        status2, body2 = post_raw(url, json.dumps({"event": "deploy"}))
        ok("节流窗口内第二发 429", status2 == 429, (status2, body2))
        throttled_doc = wait_decision(lambda d: any(
            e.get("outcome") == "throttled" and e.get("targetID") == task_id
            for e in d.get("entries") or []))
        ok("日志记录 throttled",
           any(e.get("outcome") == "throttled"
               and e.get("reasonCode") == "throttled"
               and e.get("source") == "webhook"
               for e in throttled_doc.get("entries") or []), throttled_doc)
        raw_log = json.dumps(throttled_doc, ensure_ascii=False)
        ok("日志响应不含请求体哨兵/签名/token",
           sentinel not in raw_log and "deploy" not in raw_log
           and (row.get("webhookURL") or "http://__unlikely__") not in raw_log)

        # ---- 禁用深链任务 ----
        call("POST", "/agent/tasks/create", {
            "name": names["disabled"], "prompt": "dl", "hour": 9, "minute": 0,
            "trigger": {"kind": "deeplink", "value": f"dl-{tag}"}})
        call("POST", "/agent/tasks/enable", {"name": names["disabled"], "enabled": False})
        call("POST", "/open-url", {"url": f"desire://task/dl-{tag}"})
        disabled_doc = wait_decision(lambda d: any(
            e.get("outcome") == "disabled" and e.get("targetName") == names["disabled"]
            for e in d.get("entries") or []))
        ok("禁用深链任务记录 disabled（source deeplink）",
           any(e.get("outcome") == "disabled" and e.get("source") == "deeplink"
               for e in disabled_doc.get("entries") or []), disabled_doc)

        # ---- 文件夹路径不可读 ----
        missing_path = f"/tmp/desire-missing-folder-{tag}/never"
        call("POST", "/agent/tasks/create", {
            "name": names["folder"], "prompt": "folder", "minutes": 1440,
            "trigger": {"kind": "folder", "value": missing_path,
                        "debounceSeconds": 0, "minIntervalSeconds": 0}})
        ignored_doc = wait_decision(lambda d: any(
            e.get("outcome") == "ignored" and e.get("targetName") == names["folder"]
            for e in d.get("entries") or []))
        ok("不可读文件夹记录 ignored/path-unreadable",
           any(e.get("outcome") == "ignored"
               and e.get("reasonCode") == "path-unreadable"
               and e.get("source") == "folder"
               for e in ignored_doc.get("entries") or []), ignored_doc)

        seeded = call("POST", "/agent/tasks/runs/seed", {
            "name": names["webhook"], "success": True, "output": "seed-for-clear"})
        seed_id = seeded.get("id") or ""
        ok("夹具：种入一条任务运行记录用于清理隔离断言",
           seeded.get("ok") is True and bool(seed_id), seeded)

        # ---- 工作流 webhook 202 runId 与运行记录一致 ----
        tpl = call("POST", "/workflow/template", {"template": "load-more", "url": page_url})
        wf_id = (tpl.get("workflow") or {}).get("id") or ""
        created_wf = bool(wf_id)
        ok("临时工作流创建", created_wf, tpl)
        if wf_id:
            call("POST", "/workflow/edit", {"id": wf_id, "op": "replace", "steps": [
                {"kind": "navigate", "selectors": [], "url": page_url, "sensitive": False}]})
            call("POST", "/workflow/edit", {"id": wf_id, "op": "inputs", "inputs": [
                {"name": "note", "required": False}]})
            enabled = call("POST", "/workflow/webhook", {"id": wf_id, "enabled": True})
            wf_url = enabled.get("url") or ""
            deadline = time.time() + 8
            while not wf_url and time.time() < deadline:
                wf_url = call("GET", f"/workflow/webhook?id={wf_id}").get("url") or ""
                if not wf_url:
                    time.sleep(0.2)
            ok("工作流 webhook 启用并返回 URL", bool(wf_url), enabled)
            if wf_url:
                status, body = post_raw(wf_url, json.dumps({"note": f"WF-{tag}-{sentinel}"}))
                wf_run_id = body.get("runId") or ""
                ok("工作流 202 accepted 带 runId",
                   status == 202 and body.get("accepted") is True and bool(wf_run_id),
                   (status, body))
                wf_log = wait_decision(lambda d: any(
                    e.get("surface") == "workflow" and e.get("runID") == wf_run_id
                    for e in d.get("entries") or []))
                wf_entry = next((e for e in wf_log.get("entries") or []
                                 if e.get("surface") == "workflow" and e.get("runID") == wf_run_id), {})
                ok("日志记录工作流 accepted + runId + target",
                   wf_entry.get("outcome") == "accepted"
                   and wf_entry.get("reasonCode") == "accepted"
                   and wf_entry.get("targetID") == wf_id, wf_entry)
                found_run = {}
                deadline = time.time() + 20
                while time.time() < deadline:
                    runs = call("GET", f"/workflow/runs?id={wf_id}").get("runs") or []
                    found_run = next((r for r in runs if r.get("id") == wf_run_id), {})
                    if found_run:
                        break
                    time.sleep(0.25)
                ok("工作流运行记录 id == 202 runId",
                   found_run.get("id") == wf_run_id
                   and found_run.get("workflowID") == wf_id, found_run)
                ok("工作流日志不含请求体哨兵",
                   sentinel not in json.dumps(wf_log, ensure_ascii=False))
                filtered_wf = decisions(surface="workflow", workflowID=wf_id)
                ok("按 workflowID/surface 过滤命中且不含 task",
                   all(e.get("surface") == "workflow" and e.get("targetID") == wf_id
                       for e in filtered_wf.get("entries") or [])
                   and (filtered_wf.get("count") or 0) >= 1, filtered_wf)
        limited = decisions(surface="task", limit=1)
        ok("limit=1 / surface=task 过滤生效",
           len(limited.get("entries") or []) == 1
           and (limited.get("entries") or [{}])[0].get("surface") == "task"
           and limited.get("count") == 1, limited)

        storage = pathlib.Path(instance_data_dir()) / "storage" / "agent-trigger-decisions.json"
        deadline = time.time() + 3
        while time.time() < deadline and not storage.is_file():
            time.sleep(0.1)
        ok("决策日志落盘到 DiskStore 文件", storage.is_file(), str(storage))

        cleared = call("POST", "/agent/tasks/triggers/decisions/clear", {
            "confirm": True, "taskID": task_id})
        after_clear = decisions(taskID=task_id)
        ok("按 taskID 清理仅移除该任务条目",
           cleared.get("ok") is True and (cleared.get("removed") or 0) >= 1
           and len(after_clear.get("entries") or []) == 0
           and (after_clear.get("total") or 0) >= 1, (cleared, after_clear))
        keep_runs = call("GET", f"/agent/tasks/runs?name={urllib.parse.quote(names['webhook'])}").get("runs") or []
        ok("清理日志不删任务/运行历史",
           any(t.get("name") == names["webhook"]
               for t in call("GET", "/agent/tasks").get("tasks") or [])
           and any(r.get("id") == seed_id for r in keep_runs), (seed_id, keep_runs[:2]))
        cleared_all = call("POST", "/agent/tasks/triggers/decisions/clear", {"confirm": True})
        ok("全量清理后日志为空", cleared_all.get("ok") is True
           and len(decisions().get("entries") or []) == 0, cleared_all)

        shot = call("GET", "/panel/snapshot?name=triggerdecisions", timeout=60)
        p = pathlib.Path(shot.get("path") or "")
        ok("快照 triggerdecisions PNG",
           p.is_file() and p.stat().st_size > 1000,
           {k: v for k, v in shot.items() if k != "path"})
    finally:
        for name in names.values():
            try:
                call("POST", "/agent/tasks/remove", {"name": name})
            except Exception:
                pass
        if created_wf and wf_id:
            try:
                call("POST", "/workflow/delete", {"id": wf_id})
            except Exception:
                pass
        try:
            call("POST", "/agent/tasks/triggers/decisions/clear", {"confirm": True})
        except Exception:
            pass
        page_server.shutdown()
    failed = [label for label, value in checks if not value]
    print(f"\n触发决策日志 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  -", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
