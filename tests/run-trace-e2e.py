#!/usr/bin/env python3
"""运行关联 Trace E2E（v0.9.33 W-03）。

覆盖真实触发链：
- 命令链：/trace?chainID= 得 chain → step job → artifact 的显式边，列表带 traceID；
- 定时任务（jobTemplate 链）：runID → chain → job → artifact，delivered 只显示 accepted；
- 定时工作流 + 离屏工作流：runID → workflow / workflowRunID 自根，列表带 traceID；
- 作业重试：retryOf 复制 traceID、retry-of 显式边；删掉原作业后缺引用显示 missing；
- 审批/未知恢复：waitingApproval 与 waitingConfirmation 独立节点；DEBUG 种子可复用 jobID；
- /trace 错误码、runtrace 快照、无 prompt/params/output/receipt/上下文泄漏。

用法：python3 tests/run-trace-e2e.py（bash tests/run-targeted.sh run-trace）
前置：封闭实例（run-targeted 起）。不占前台。
"""
import datetime
import http.server
import json
import os
import pathlib
import shutil
import sys
import tempfile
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
          + ("" if cond or not detail else f" — {str(detail)[:420]}"))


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


def iso(dt):
    return dt.astimezone(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"


class PageHandler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        body = (b"<!doctype html><html><head><meta charset='utf-8'><title>trace</title></head>"
                b"<body><h1>trace fixture</h1>"
                b"<button id='more' onclick=\"document.getElementById('more').textContent='Loaded'\">"
                b"Load more</button></body></html>")
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)


def chain_command(script, *args):
    return {"kind": "command",
            "params": {"tool": "python3",
                       "args": json.dumps(["-c", script, *args])}}


def node(trace, node_id):
    return next((n for n in trace.get("nodes") or [] if n.get("id") == node_id), None)


def nodes_of(trace, kind):
    return [n for n in trace.get("nodes") or [] if n.get("kind") == kind]


def has_edge(trace, relation):
    return any(e.get("relation") == relation for e in trace.get("edges") or [])


def wait_chain(predicate, timeout=40):
    deadline = time.time() + timeout
    rows = []
    while time.time() < deadline:
        rows = call("GET", "/jobs/chains").get("chains") or []
        hit = next((r for r in rows if predicate(r)), None)
        if hit:
            return hit
        time.sleep(0.3)
    return None


def wait_job(job_id, timeout=25):
    deadline = time.time() + timeout
    row = None
    while time.time() < deadline:
        rows = call("GET", "/jobs?limit=300").get("jobs") or []
        row = next((r for r in rows if str(r.get("id", "")).lower() == job_id.lower()), None)
        if row and row.get("state") in ("failed", "done", "cancelled"):
            return row
        time.sleep(0.25)
    return row


def wait_workflow_runs(wf_id, predicate, timeout=45):
    deadline = time.time() + timeout
    rows = []
    while time.time() < deadline:
        rows = call("GET", f"/workflow/runs?id={urllib.parse.quote(wf_id)}").get("runs") or []
        hit = next((r for r in rows if predicate(r)), None)
        if hit:
            return hit
        time.sleep(0.35)
    return None


def wait_task_run(task_name, predicate=lambda r: True, timeout=15):
    deadline = time.time() + timeout
    row = None
    while time.time() < deadline:
        rows = call("GET", f"/agent/tasks/runs?name={urllib.parse.quote(task_name)}&limit=50").get("runs") or []
        row = next((r for r in rows if r.get("taskName") == task_name and predicate(r)), None)
        if row:
            return row
        time.sleep(0.25)
    return row


def wait_chain_by_trace(trace_id, timeout=40):
    return wait_chain(
        lambda r: r.get("traceID") == trace_id and r.get("state") in ("finished", "stopped"),
        timeout)


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    tag = uuid.uuid4().hex[:6]
    secret = f"trace-secret-{tag}"
    tempdir = tempfile.mkdtemp(prefix="desire-run-trace-e2e-")
    artifact_dir = os.path.join(tempdir, "artifact")
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), PageHandler)
    base_url = f"http://127.0.0.1:{server.server_address[1]}"
    threading.Thread(target=server.serve_forever, daemon=True).start()

    templates = []
    tasks = []
    workflows = []
    jobs = []
    unknown_calls = []
    unknown_specs = []
    lock_overridden = False

    try:
        # 锁屏时定时投递被 SessionGuard 合法挂起；E2E 用现成 DEBUG 开关放行调度路径
        # （锁屏挂起语义由 batch6 专测），结束恢复系统真值。
        call("POST", "/diag/screen-lock", {"locked": False})
        lock_overridden = True
        # ---------- 1) 命令链：chain → step job → artifact ----------
        chain_name = f"TRACE-CHAIN-{tag}"
        writer = (
            "import json, os, sys\n"
            "os.makedirs(sys.argv[1], exist_ok=True)\n"
            f"path = os.path.join(sys.argv[1], 'report-{tag}.txt')\n"
            "open(path, 'w').write('artifact')\n"
            "print('@@desire:artifact ' + json.dumps({'path': path}))\n"
            f"SECRET = {secret!r}\n"
            "print(SECRET)\n"
        )
        steps = [
            chain_command(writer, artifact_dir),
            chain_command("print('step two done')"),
        ]
        saved = call("POST", "/jobs/templates", {"name": chain_name, "steps": steps})
        if saved.get("ok"):
            templates.append(saved.get("id"))
        started = call("POST", "/jobs/templates",
                       {"action": "run", "name": chain_name, "report": "none"})
        chain_id = started.get("chainID") or ""
        chain_row = wait_chain(lambda r: r.get("chainID") == chain_id and r.get("state") == "finished", 40)
        ok("命令链完成且链记录带 traceID == 自身 chainID",
           started.get("ok") is True and bool(chain_id) and chain_row is not None
           and chain_row.get("traceID") == chain_id, (started, chain_row))
        trace = call("GET", f"/trace?chainID={chain_id}")
        raw = json.dumps(trace, ensure_ascii=False)
        chain_node = node(trace, f"chain:{chain_id}")
        step_jobs = nodes_of(trace, "job")
        artifacts = nodes_of(trace, "artifact")
        ok("链 Trace：根为 chain、状态 succeeded、包含两步 job 与产物",
           trace.get("ok") is True and trace.get("traceID") == chain_id
           and trace.get("roots") == [f"chain:{chain_id}"]
           and chain_node is not None and chain_node.get("status") == "succeeded"
           and len(step_jobs) == 2 and len(artifacts) >= 1
           and any(str((a.get("refs") or {}).get("artifactPath", "")).startswith(artifact_dir)
                   for a in artifacts),
           (trace.get("roots"), [(n.get("id"), n.get("status")) for n in trace.get("nodes") or []]))
        ok("链 Trace：显式 step-1/step-2/produced 边齐全，无 params/prompt/secret 泄漏",
           has_edge(trace, "step-1") and has_edge(trace, "step-2")
           and has_edge(trace, "produced")
           and secret not in raw and '"params"' not in raw and '"prompt"' not in raw
           and '"output"' not in raw and '"receipt"' not in raw)
        job_rows = {r.get("id"): r for r in (call("GET", "/jobs?limit=300").get("jobs") or [])}
        step_ids = [n["id"].split("job:", 1)[1] for n in step_jobs]
        ok("链步骤作业在 /jobs 带同一 traceID",
           len(step_ids) == 2 and all(
               (job_rows.get(jid) or {}).get("traceID") == chain_id for jid in step_ids),
           [(jid, (job_rows.get(jid) or {}).get("traceID")) for jid in step_ids])

        # ---------- 2) 定时任务 + jobTemplate 链：runID → chain → job → artifact ----------
        task_name = f"trace-task-{tag}"
        now = datetime.datetime.now(datetime.timezone.utc)
        created = call("POST", "/agent/tasks/create", {
            "name": task_name, "prompt": "", "jobTemplate": chain_name,
            "onceAt": iso(now + datetime.timedelta(seconds=60)),
        })
        if created.get("ok"):
            tasks.append(task_name)
        fired = call("POST", "/agent/tasks/evaluate",
                     {"now": iso(now + datetime.timedelta(seconds=120))})
        ok("定时任务到点触发（jobTemplate 链）",
           created.get("ok") is True and task_name in (fired.get("fired") or []), (created, fired))
        task_run = wait_task_run(task_name)
        run_id = (task_run or {}).get("id") or ""
        ok("任务运行记录带 traceID == runID",
           bool(run_id) and (task_run or {}).get("traceID") == run_id, task_run)
        scheduled_chain = wait_chain_by_trace(run_id, 40)
        ok("定时链共享 runID traceID 并完成",
           scheduled_chain is not None and scheduled_chain.get("traceID") == run_id,
           scheduled_chain)
        run_trace = call("GET", f"/trace?runID={run_id}")
        run_raw = json.dumps(run_trace, ensure_ascii=False)
        run_node = node(run_trace, f"run:{run_id}")
        run_chain_node = node(run_trace, f"chain:{(scheduled_chain or {}).get('chainID', '')}")
        run_jobs = nodes_of(run_trace, "job")
        run_artifacts = nodes_of(run_trace, "artifact")
        ok("定时 Trace：根为 run，delivered 仅 accepted（不冒充成功）",
           run_trace.get("ok") is True and run_trace.get("roots") == [f"run:{run_id}"]
           and run_node is not None and run_node.get("status") == "accepted",
           (run_trace.get("roots"), run_node))
        ok("定时 Trace：run → chain → step job → artifact 全链路可达",
           run_chain_node is not None and run_chain_node.get("status") == "succeeded"
           and len(run_jobs) == 2 and len(run_artifacts) >= 1
           and any(e.get("from") == f"run:{run_id}"
                   and e.get("to") == run_chain_node.get("id")
                   and e.get("relation") == "started" for e in run_trace.get("edges") or [])
           and has_edge(run_trace, "step-1") and has_edge(run_trace, "produced"),
           [(n.get("id"), n.get("status")) for n in run_trace.get("nodes") or []])
        ok("定时 Trace：不暴露命令参数/输出/提示词/敏感文本",
           secret not in run_raw and '"params"' not in run_raw and '"prompt"' not in run_raw
           and '"output"' not in run_raw and '"receipt"' not in run_raw
           and '"logFile"' not in run_raw)

        # ---------- 3) 定时工作流 + 离屏工作流 ----------
        tpl = call("POST", "/workflow/template",
                   {"template": "load-more", "url": f"{base_url}/page"})
        wf = tpl.get("workflow") or {}
        wf_id = wf.get("id") or ""
        if wf_id:
            workflows.append(wf_id)
        ok("前置：模板工作流创建成功", tpl.get("ok") is True and bool(wf_id), tpl)
        sched = call("POST", "/workflow/schedule", {"id": wf_id, "everyMinutes": "5"})
        wf_task = sched.get("name") or ""
        if sched.get("ok") and wf_task:
            tasks.append(wf_task)
        now2 = datetime.datetime.now(datetime.timezone.utc)
        wf_fired = call("POST", "/agent/tasks/evaluate",
                        {"now": iso(now2 + datetime.timedelta(minutes=10))})
        ok("定时工作流任务到点触发",
           sched.get("ok") is True and wf_task in (wf_fired.get("fired") or []), (sched, wf_fired))
        wf_task_run = wait_task_run(wf_task, timeout=20) if wf_task else None
        wf_run_id = (wf_task_run or {}).get("id") or ""
        sched_wf_run = wait_workflow_runs(
            wf_id, lambda r: r.get("traceID") == wf_run_id and bool(wf_run_id), 45)
        ok("定时工作流运行记录带 runID traceID",
           wf_task_run is not None and (wf_task_run or {}).get("traceID") == wf_run_id
           and sched_wf_run is not None and sched_wf_run.get("traceID") == wf_run_id
           and sched_wf_run.get("trigger") == "scheduled",
           (wf_task_run, sched_wf_run))
        wf_trace = call("GET", f"/trace?runID={wf_run_id}")
        wf_node = node(wf_trace, f"workflow:{(sched_wf_run or {}).get('id', '')}")
        ok("定时工作流 Trace：run → workflow 显式 started 边，状态来自运行结果",
           wf_trace.get("ok") is True and wf_trace.get("roots") == [f"run:{wf_run_id}"]
           and wf_node is not None
           and wf_node.get("status") == ("succeeded" if (sched_wf_run or {}).get("ok") else "failed")
           and any(e.get("from") == f"run:{wf_run_id}"
                   and e.get("to") == wf_node.get("id")
                   and e.get("relation") == "started" for e in wf_trace.get("edges") or []),
           (wf_trace.get("roots"), wf_node, sched_wf_run))

        off = call("POST", "/workflow/run-offscreen", {"id": wf_id}, timeout=90)
        off_run = wait_workflow_runs(
            wf_id, lambda r: r.get("trigger") == "offscreen" and bool(r.get("traceID")), 45)
        ok("离屏工作流回放完成并写历史",
           off.get("ok") is True and off_run is not None
           and off_run.get("traceID") == off_run.get("id"),
           (off, off_run))
        off_trace = call("GET", f"/trace?workflowRunID={(off_run or {}).get('id', '')}")
        off_node = node(off_trace, f"workflow:{(off_run or {}).get('id', '')}")
        ok("手动/离屏工作流 Trace：无上游时以 workflowRun 自身为根",
           off_trace.get("ok") is True
           and off_trace.get("traceID") == (off_run or {}).get("id")
           and off_trace.get("roots") == [f"workflow:{(off_run or {}).get('id', '')}"]
           and off_node is not None
           and off_node.get("status") == ("succeeded" if (off_run or {}).get("ok") else "failed"),
           (off_trace.get("roots"), off_node))

        # ---------- 4) 作业重试 + 缺引用 missing ----------
        fail_title = f"trace-fail-{tag}"
        started_job = call("POST", "/jobs/run", {
            "tool": "python3",
            "args": ["-c", "import sys; print('trace fail'); sys.exit(2)"],
            "title": fail_title, "report": "none", "timeoutMinutes": 1,
        })
        old_job = started_job.get("id") or started_job.get("jobID") or ""
        if old_job:
            jobs.append(old_job)
        old_row = wait_job(old_job) if old_job else None
        ok("失败作业自有 traceID 并终态 failed",
           bool(old_job) and old_row is not None and old_row.get("state") == "failed"
           and old_row.get("traceID") == old_job, old_row)
        retried = call("POST", "/jobs/retry", {"id": old_job})
        new_job = retried.get("jobID") or ""
        if new_job:
            jobs.append(new_job)
        new_row = wait_job(new_job) if new_job else None
        ok("重试作业复制原 traceID 且 retryOf 指向原作业",
           retried.get("ok") is True and new_row is not None
           and new_row.get("state") == "failed"
           and new_row.get("retryOf") == old_job
           and new_row.get("traceID") == old_job, (retried, new_row))
        new_trace = call("GET", f"/trace?jobID={new_job}")
        ok("重试 Trace：原作业与新作业同组并有 retry-of 边",
           new_trace.get("ok") is True
           and node(new_trace, f"job:{old_job}") is not None
           and node(new_trace, f"job:{new_job}") is not None
           and has_edge(new_trace, "retry-of")
           and new_trace.get("roots") == [f"job:{new_job}"],
           (new_trace.get("roots"), new_trace.get("edges")))
        deleted = call("POST", "/jobs/action", {"action": "delete", "id": old_job})
        missing_trace = call("GET", f"/trace?jobID={new_job}")
        missing_node = node(missing_trace, f"job:{old_job}")
        ok("原作业被删后缺引用出现在 missing 列表与 missing 节点",
           deleted.get("ok") is True
           and f"job:{old_job}" in (missing_trace.get("missing") or [])
           and missing_node is not None and missing_node.get("status") == "missing"
           and missing_node.get("missing") is True, (missing_trace.get("missing"), missing_node))
        gone = call("GET", f"/trace?jobID={old_job}")
        ok("查询已删作业返回 not-found", gone.get("ok") is False
           and gone.get("code") == "not-found", gone)

        # ---------- 5) 审批 / 未知恢复节点独立 ----------
        approval_seed = call("POST", "/diag/jobs/seed", {
            "title": f"trace-approval-{tag}", "kind": "office", "state": "needsApproval"})
        approval_job = approval_seed.get("id") or ""
        if approval_job:
            jobs.append(approval_job)
        approval_trace = call("GET", f"/trace?jobID={approval_job}")
        approval_nodes = [n for n in approval_trace.get("nodes") or []
                          if n.get("kind") == "approval" and n.get("status") == "waitingApproval"]
        job_node = node(approval_trace, f"job:{approval_job}")
        ok("审批中作业：job waitingApproval + approval waitingApproval 独立节点与边",
           approval_seed.get("ok") is True and job_node is not None
           and job_node.get("status") == "waitingApproval"
           and len(approval_nodes) == 1
           and has_edge(approval_trace, "awaiting-approval"), approval_trace)

        unknown_seed = call("POST", "/diag/jobs/seed", {
            "title": f"trace-unknown-{tag}", "kind": "agent"})
        unknown_job = unknown_seed.get("id") or ""
        if unknown_job:
            jobs.append(unknown_job)
            unknown_specs.append(unknown_job)
        call_id = f"call-trace-{tag}"
        simulated = call("POST", "/resident/unknown/simulate", {
            "id": unknown_job, "callID": call_id, "title": f"trace unknown {tag}",
            "tool": "sendOutboundMessage", "argsDigest": "d" * 64,
        })
        if simulated.get("ok"):
            unknown_calls.append((call_id, unknown_job))
        unknown_trace = call("GET", f"/trace?jobID={unknown_job}")
        confirm_nodes = [n for n in unknown_trace.get("nodes") or []
                         if n.get("kind") == "approval" and n.get("status") == "waitingConfirmation"]
        unknown_job_node = node(unknown_trace, f"job:{unknown_job}")
        ok("未知副作用：job running + confirmation waitingConfirmation（不是 waitingApproval）",
           simulated.get("ok") is True and simulated.get("id") == unknown_job
           and unknown_job_node is not None and unknown_job_node.get("status") == "running"
           and len(confirm_nodes) >= 1
           and all(n.get("status") != "waitingApproval" for n in unknown_trace.get("nodes") or [])
           and has_edge(unknown_trace, "needs-confirmation"), (simulated, unknown_trace))

        # ---------- 6) 错误码、快照、列表旧字段兼容 ----------
        bad_missing = call("GET", "/trace")
        bad_two = call("GET", f"/trace?runID={uuid.uuid4()}&jobID={old_job}")
        bad_uuid = call("GET", "/trace?jobID=not-a-uuid")
        ok("错误码：空/多参数/坏 UUID → invalid-query",
           bad_missing.get("ok") is False and bad_missing.get("code") == "invalid-query"
           and bad_two.get("ok") is False and bad_two.get("code") == "invalid-query"
           and bad_uuid.get("ok") is False and bad_uuid.get("code") == "invalid-query",
           (bad_missing, bad_two, bad_uuid))
        unknown_query = call("GET", f"/trace?jobID={uuid.uuid4()}")
        ok("错误码：合法 UUID 无记录 → not-found",
           unknown_query.get("ok") is False and unknown_query.get("code") == "not-found",
           unknown_query)

        snap = call("GET", "/panel/snapshot?name=runtrace&width=640&height=420")
        ok("runtrace 快照可拍且固定节点可见",
           bool(snap.get("path")) and pathlib.Path(snap.get("path", "")).is_file()
           and snap.get("nodeCount") == 4
           and str(snap.get("root", "")).startswith("run:")
           and snap.get("missing") == 0 and snap.get("truncated") is False, snap)

        listed_chains = call("GET", "/jobs/chains")
        listed_jobs = call("GET", "/jobs?limit=300")
        listed_wf = call("GET", f"/workflow/runs?id={urllib.parse.quote(wf_id)}")
        listed_tasks = call("GET", f"/agent/tasks/runs?limit=100")
        ok("列表兼容：/jobs /jobs/chains /workflow/runs /agent/tasks/runs 保留旧字段并带 traceID",
           isinstance(listed_chains.get("chains"), list)
           and isinstance(listed_jobs.get("jobs"), list)
           and isinstance(listed_wf.get("runs"), list)
           and isinstance(listed_tasks.get("runs"), list)
           and any(r.get("traceID") == chain_id for r in listed_chains.get("chains") or [])
           and any(r.get("traceID") == run_id for r in listed_tasks.get("runs") or [])
           and any(r.get("traceID") for r in listed_wf.get("runs") or [])
           and any(r.get("id") and r.get("state") for r in listed_jobs.get("jobs") or []),
           "list fields")
    finally:
        try:
            server.shutdown()
        except Exception:
            pass
        for call_id, job_id in unknown_calls:
            try:
                call("POST", "/resident/unknown/resolve", {
                    "callID": call_id, "action": "cancel", "jobID": job_id,
                })
            except Exception:
                pass
        for job_id in unknown_specs:
            try:
                call("POST", "/resident/clear", {"id": job_id})
            except Exception:
                pass
        if workflows:
            wf_id = workflows[0]
            try:
                call("POST", "/workflow/runs/clear", {"id": wf_id})
            except Exception:
                pass
            try:
                call("POST", "/workflow/delete", {"id": wf_id})
            except Exception:
                pass
        for task_name in tasks:
            try:
                call("POST", "/agent/tasks/remove", {"name": task_name})
            except Exception:
                pass
        for template_id in templates:
            if template_id:
                try:
                    call("POST", "/jobs/templates", {"action": "delete", "id": template_id})
                except Exception:
                    pass
        for job_id in jobs:
            if job_id:
                try:
                    call("POST", "/jobs/action", {"action": "delete", "id": job_id})
                except Exception:
                    pass
        if lock_overridden:
            try:
                call("POST", "/diag/screen-lock", {})
            except Exception:
                pass
        shutil.rmtree(tempdir, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\n运行 Trace E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
