#!/usr/bin/env python3
"""Office 批量转换 manifest / 取消 / 失败项补跑 E2E（v0.9.33 W-06）。

覆盖：
- CSV/JSON 正常转换 + 坏 JSON 失败：Converted/manifest.json 逐项状态/错误码/相对路径，
  输出可读非空，源 SHA 不变；失败项无输出；
- 修复坏 JSON 后 /office/batch/retry 只补 failed，done 输出 SHA/mtime 不变，新 Job retryOf/traceID，
  .bak 存在、done attempts 不变、failed attempts 递增；
- no-failed-items / 活动任务 job-active / 非 office 任务 not-office-batch / unknown invalid-job；
- 坏/缺 manifest → manifest-invalid / manifest-missing；
- DEBUG next hold 后 /jobs/cancel：已完成项保留、剩余 cancelled 无输出、Job cancelled、源不变；
- officebatchdetail 快照；manifest 不含文件正文/敏感数据。

用法：python3 tests/office-batch-retry-e2e.py（bash tests/run-targeted.sh office-batch-retry）
前置：封闭实例（run-targeted 起）。不占前台。
"""
import hashlib
import json
import pathlib
import re
import shutil
import sys
import tempfile
import time
import urllib.error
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


def call(method, path, body=None, timeout=90):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def job_row(job_id):
    rows = call("GET", "/jobs?limit=300").get("jobs") or []
    return next((r for r in rows if str(r.get("id", "")).lower() == job_id.lower()), None)


def wait_job(job_id, states=("done", "failed", "cancelled"), timeout=45):
    deadline = time.time() + timeout
    row = None
    while time.time() < deadline:
        row = job_row(job_id)
        if row and row.get("state") in states:
            return row
        time.sleep(0.2)
    return row


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def find_manifest(folder):
    candidates = sorted(pathlib.Path(folder).glob("Converted*/manifest.json"))
    return candidates[-1] if candidates else None


def wait_manifest(folder, predicate, timeout=30):
    deadline = time.time() + timeout
    last = {}
    while time.time() < deadline:
        path = find_manifest(folder)
        if path:
            try:
                last = json.loads(path.read_text(encoding="utf-8"))
            except Exception:
                last = {}
            if last and predicate(last):
                return last
        time.sleep(0.1)
    return last


def start_batch(folder, format="md"):
    return call("POST", "/office/batch",
                {"folder": str(folder), "format": format, "recursive": True})


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    tag = uuid.uuid4().hex[:6]
    work = pathlib.Path(tempfile.mkdtemp(prefix=f"desire-w06-{tag}-"))
    main_folder = work / "docs"
    cancel_folder = work / "cancel"
    main_folder.mkdir(parents=True)
    cancel_folder.mkdir(parents=True)
    jobs = []
    retries = []
    seeded = []
    holds = []
    try:
        good1 = main_folder / "table.csv"
        good2 = main_folder / "data.json"
        broken = main_folder / "broken.json"
        good1.write_text("name,qty\nA,1\nB,2\n", encoding="utf-8")
        good2.write_text('{"a":1,"b":[2,3]}', encoding="utf-8")
        broken.write_text("{ invalid json", encoding="utf-8")
        source_meta = {p.name: sha(p) for p in (good1, good2, broken)}

        # 1) 初次批量：2 成功 + 1 坏 JSON 失败
        started = start_batch(main_folder, "md")
        job1 = started.get("jobID") or ""
        if job1:
            jobs.append(job1)
        ok("前置：/office/batch 返回 jobID", started.get("ok") is True and bool(job1), started)
        row = wait_job(job1)
        ok("初次批量完成（部分成功 job done）", row is not None and row.get("state") == "done", row)
        output_dir = pathlib.Path((row or {}).get("artifactURL") or "")
        mf = output_dir / "manifest.json" if str(output_dir) else pathlib.Path("")
        ok("输出目录写入 manifest.json 且覆盖前留 .bak",
           bool(str(output_dir)) and mf.is_file()
           and (output_dir / "manifest.json.bak").is_file(),
           sorted(p.name for p in output_dir.glob("*")) if output_dir.exists() else None)
        view = call("GET", f"/office/batch/manifest?jobID={job1}")
        summary = view.get("summary") or {}
        by_source = {i.get("source"): i for i in view.get("items") or []}
        ok("manifest 端点返回计数与逐项状态/错误码/相对路径",
           view.get("ok") is True and summary.get("total") == 3
           and summary.get("done") == 2 and summary.get("failed") == 1
           and by_source.get("table.csv", {}).get("state") == "done"
           and by_source.get("data.json", {}).get("state") == "done"
           and by_source.get("broken.json", {}).get("state") == "failed"
           and by_source.get("broken.json", {}).get("errorCode") == "conversion-failed"
           and by_source.get("table.csv", {}).get("attempts") == 1
           and by_source.get("broken.json", {}).get("attempts") == 1
           and all(not str(i.get("source", "")).startswith("/") for i in view.get("items") or [])
           and "name,qty" not in json.dumps(view), view)
        out1 = output_dir / str(by_source.get("table.csv", {}).get("output") or "")
        out2 = output_dir / str(by_source.get("data.json", {}).get("output") or "")
        ok("done 输出可读非空、失败项无输出、源文件 SHA 不变",
           out1.is_file() and out1.stat().st_size > 0
           and "name" in out1.read_text(encoding="utf-8", errors="ignore")
           and out2.is_file() and out2.stat().st_size > 0
           and "a" in out2.read_text(encoding="utf-8", errors="ignore")
           and not (output_dir / "broken.md").exists()
           and all(sha(main_folder / n) == h for n, h in source_meta.items()),
           (str(out1), str(out2), sorted(p.name for p in output_dir.glob("*"))))

        # 2) 修复失败源后局部重试
        out1_sha, out1_mtime = sha(out1), out1.stat().st_mtime_ns
        out2_sha, out2_mtime = sha(out2), out2.stat().st_mtime_ns
        broken.write_text('{"fixed": true}', encoding="utf-8")
        retry = call("POST", "/office/batch/retry", {"jobID": job1})
        job2 = retry.get("jobID") or ""
        if job2:
            retries.append(job2)
        ok("retry 创建新 job（retryOf 原 job、retried=1、kept=2）",
           retry.get("ok") is True and bool(job2) and job2 != job1
           and retry.get("retryOf") == job1 and retry.get("retried") == 1
           and retry.get("kept") == 2, retry)
        row2 = wait_job(job2)
        row1 = job_row(job1)
        ok("重试 Job retryOf/同 traceID 且完成；原 Job 保留",
           row2 is not None and row2.get("state") == "done"
           and row2.get("retryOf") == job1
           and row2.get("traceID") == row1.get("traceID")
           and row1 is not None and row1.get("state") == "done", (row1, row2))
        view2 = call("GET", f"/office/batch/manifest?jobID={job1}")
        summary2 = view2.get("summary") or {}
        items2 = {i.get("source"): i for i in view2.get("items") or []}
        out3 = output_dir / str(items2.get("broken.json", {}).get("output") or "")
        ok("重试只补 failed：全部 done、done attempts 不变、failed attempts=2、新输出出现",
           summary2.get("done") == 3 and summary2.get("failed") == 0
           and items2.get("table.csv", {}).get("attempts") == 1
           and items2.get("data.json", {}).get("attempts") == 1
           and items2.get("broken.json", {}).get("attempts") == 2
           and items2.get("broken.json", {}).get("state") == "done"
           and out3.is_file() and out3.stat().st_size > 0
           and "fixed" in out3.read_text(encoding="utf-8", errors="ignore"), (summary2, items2))
        ok("已完成输出 SHA/修改时间未变（不重跑 done）",
           sha(out1) == out1_sha and out1.stat().st_mtime_ns == out1_mtime
           and sha(out2) == out2_sha and out2.stat().st_mtime_ns == out2_mtime)
        ok("manifest .bak 存在且不含源文件正文",
           (output_dir / "manifest.json.bak").is_file()
           and "name,qty" not in (output_dir / "manifest.json").read_text(encoding="utf-8"))
        again = call("POST", "/office/batch/retry", {"jobID": job1})
        ok("无 failed 再 retry → no-failed-items",
           again.get("ok") is False and again.get("code") == "no-failed-items", again)

        # 3) 活动取消（next hold 确定性挂起）
        for i in range(3):
            (cancel_folder / f"c{i}.csv").write_text(f"h\nv{i}\n", encoding="utf-8")
        cancel_meta = {p.name: sha(p) for p in cancel_folder.glob("*.csv")}
        armed = call("POST", "/diag/office-batch/hold", {"next": True})
        started_c = start_batch(cancel_folder, "md")
        job_c = started_c.get("jobID") or ""
        if job_c:
            jobs.append(job_c)
            holds.append(job_c)
        first = wait_manifest(cancel_folder,
                              lambda m: sum(1 for i in m.get("items") or []
                                            if i.get("state") == "done") >= 1,
                              timeout=20)
        active_retry = call("POST", "/office/batch/retry", {"jobID": job_c})
        ok("活动批量 retry → job-active（不抢跑）",
           armed.get("ok") is True and started_c.get("ok") is True
           and active_retry.get("ok") is False
           and active_retry.get("code") == "job-active",
           (armed, started_c, active_retry))
        cancel = call("POST", "/jobs/cancel", {"id": job_c})
        row_c = wait_job(job_c, states=("cancelled",), timeout=20)
        call("POST", "/diag/office-batch/hold", {"jobID": job_c, "release": True})
        view_c = call("GET", f"/office/batch/manifest?jobID={job_c}")
        summary_c = view_c.get("summary") or {}
        items_c = view_c.get("items") or []
        done_c = [i for i in items_c if i.get("state") == "done"]
        cancelled_c = [i for i in items_c if i.get("state") == "cancelled"]
        c_out = pathlib.Path(view_c.get("outputDir") or "")
        ok("hold 后 /jobs/cancel：Job cancelled、已完成项保留、剩余标 cancelled",
           cancel.get("ok") is True and row_c is not None and row_c.get("state") == "cancelled"
           and summary_c.get("total") == 3 and len(done_c) >= 1
           and len(done_c) + len(cancelled_c) == 3
           and all(i.get("errorCode") == "cancelled" for i in cancelled_c),
           (cancel, row_c, view_c))
        ok("取消后：已完成输出存在、被取消项无输出、源文件不变",
           bool(str(c_out)) and all(
               (c_out / str(i.get("output", ""))).is_file()
               for i in done_c if i.get("output"))
           and all(not (c_out / str(i.get("output", ""))).is_file()
                   for i in cancelled_c if i.get("output"))
           and all(sha(cancel_folder / n) == h for n, h in cancel_meta.items())
           and len(list(c_out.glob("*.md"))) == len(done_c),
           ([(i.get("source"), i.get("state"), i.get("output")) for i in items_c],
            sorted(p.name for p in c_out.glob("*")) if c_out.exists() else None))
        no_fail = call("POST", "/office/batch/retry", {"jobID": job_c})
        ok("取消后的任务无 failed → no-failed-items",
           no_fail.get("ok") is False and no_fail.get("code") == "no-failed-items", no_fail)

        # 4) 错误码 / 坏 manifest
        seeded_job = call("POST", "/diag/jobs/seed",
                          {"title": f"w06-other-{tag}", "kind": "office"})
        if seeded_job.get("ok"):
            seeded.append(seeded_job.get("id"))
        wrong_retry = call("POST", "/office/batch/retry", {"jobID": seeded_job.get("id")})
        wrong_view = call("GET", f"/office/batch/manifest?jobID={seeded_job.get('id')}")
        unknown = call("POST", "/office/batch/retry", {"jobID": str(uuid.uuid4())})
        malformed = call("POST", "/office/batch/retry", {"jobID": "not-a-uuid"})
        ok("非 office job / 未知 job / 坏参数返回稳定错误码",
           wrong_retry.get("code") == "not-office-batch"
           and wrong_view.get("code") == "not-office-batch"
           and unknown.get("code") == "invalid-job"
           and malformed.get("code") == "invalid-job",
           (wrong_retry, wrong_view, unknown, malformed))
        mf.write_text("{ broken json", encoding="utf-8")
        bad_view = call("GET", f"/office/batch/manifest?jobID={job1}")
        bad_retry = call("POST", "/office/batch/retry", {"jobID": job1})
        mf.unlink()
        missing_view = call("GET", f"/office/batch/manifest?jobID={job1}")
        missing_retry = call("POST", "/office/batch/retry", {"jobID": job1})
        ok("坏 manifest → manifest-invalid；缺 manifest → manifest-missing",
           bad_view.get("code") == "manifest-invalid"
           and bad_retry.get("code") == "manifest-invalid"
           and missing_view.get("code") == "manifest-missing"
           and missing_retry.get("code") == "manifest-missing",
           (bad_view, bad_retry, missing_view, missing_retry))

        # 5) 快照
        snap = call("GET", "/panel/snapshot?name=officebatchdetail&width=560&height=150")
        ok("officebatchdetail 快照可拍且字段正确",
           bool(snap.get("path")) and pathlib.Path(snap.get("path", "")).is_file()
           and snap.get("done") == 3 and snap.get("total") == 5
           and snap.get("failed") == 2 and snap.get("retryable") is True, snap)
    finally:
        for job_id in holds:
            try:
                call("POST", "/diag/office-batch/hold", {"jobID": job_id, "release": True})
            except Exception:
                pass
        try:
            call("POST", "/diag/office-batch/hold", {"clear": True})
        except Exception:
            pass
        for job_id in jobs + retries + seeded:
            if job_id:
                try:
                    call("POST", "/jobs/action", {"action": "delete", "id": job_id})
                except Exception:
                    pass
        shutil.rmtree(work, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nOffice 批量转换 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
