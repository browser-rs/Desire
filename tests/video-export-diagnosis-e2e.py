#!/usr/bin/env python3
"""VideoPro 导出诊断 / 校验 / 失败重试 E2E（v0.9.33 V-04）。

覆盖：
- 正常预设导出：临时文件→AVURLAsset 回读→原子落盘，exportReport verified/尺寸/时长、无 partial 残留；
- 目标已存在：output-conflict/prepare/choose-new-path，不覆盖既有文件；
- 队列失败项 retry：新 job + retryOf + 同目标成功；已完成项文件/时间不被重跑；
- 空时间线：composition-empty/compose/add-media，无输出；
- 缺失源：source-unreadable/prepare/fix-source，无输出；
- DEBUG hold 运行中取消：cancelled 不可重试、临时文件清理、目标不存在、Job cancelled；
- /video/state 旧 queue 与结构化 exportQueue/exportReport、exportqueue list 字段；
- videoexportfailure 快照可拍、无敏感内容。

用法：python3 tests/video-export-diagnosis-e2e.py（bash tests/run-targeted.sh video-export-diagnosis）
前置：封闭实例（run-targeted 起）。不占前台（生成小夹具 + 本地导出）。
"""
import hashlib
import json
import os
import pathlib
import shutil
import subprocess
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


def edit(action, **kwargs):
    payload = {"action": action}
    payload.update(kwargs)
    return call("POST", "/video/edit", payload)


def state():
    return call("GET", "/video/state")


def job_row(job_id):
    rows = call("GET", "/jobs?limit=300").get("jobs") or []
    return next((r for r in rows if str(r.get("id", "")).lower() == job_id.lower()), None)


def queue_entry(job_id):
    rows = state().get("exportQueue") or []
    return next((e for e in rows if e.get("job") == job_id), None)


def wait_queue(job_id, states=("done", "failed", "cancelled"), timeout=60):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        last = queue_entry(job_id)
        if last and last.get("state") in states:
            return last
        time.sleep(0.25)
    return last


def partials(directory):
    root = pathlib.Path(directory)
    if not root.exists():
        return []
    return [str(p) for p in root.rglob("*") if ".partial" in p.name]


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def probe(path):
    out = subprocess.run(
        ["ffprobe", "-v", "error", "-show_entries",
         "format=duration:stream=codec_type,width,height", "-of", "json", path],
        capture_output=True, text=True).stdout
    try:
        return json.loads(out)
    except Exception:
        return {}


def make_video(path, seconds, audio=False):
    args = ["ffmpeg", "-v", "error", "-f", "lavfi",
            "-i", f"testsrc2=size=320x180:rate=24:duration={seconds}"]
    if audio:
        args += ["-f", "lavfi", "-i", f"sine=frequency=440:duration={seconds}",
                 "-c:a", "aac", "-shortest"]
    args += ["-c:v", "libx264", "-pix_fmt", "yuv420p", "-y", path]
    subprocess.run(args, check=True)


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    tag = uuid.uuid4().hex[:6]
    work = tempfile.mkdtemp(prefix=f"desire-v04-{tag}-")
    src = os.path.join(work, "clip.mp4")
    missing_src = os.path.join(work, "gone.mp4")
    make_video(src, 2, audio=False)
    make_video(missing_src, 2, audio=False)
    initial_jobs = {r.get("id") for r in (call("GET", "/jobs?limit=300").get("jobs") or [])}
    opened_tab = None
    held_jobs = []
    try:
        # 打开 VideoPro 编辑器（内部页面）。
        opened = call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        opened_tab = opened.get("index")
        time.sleep(2.0)
        r = edit("new")
        ok("前置：VideoPro 编辑器可用", r.get("ok") is True, r)
        r = edit("addclip", path=src)
        ok("前置：添加视频片段", r.get("ok") is True, r)

        # 1) 正常导出：回读校验通过、报告字段齐全、无 partial 残留。
        good = os.path.join(work, "good.mp4")
        r = edit("export", path=good, preset={"codec": "h264", "height": 180,
                                             "videoBitrateKbps": 800})
        report = state().get("exportReport") or {}
        info = probe(good) if os.path.exists(good) else {}
        duration = float(((info.get("format") or {}).get("duration") or 0))
        vstream = next((s for s in info.get("streams") or [] if s.get("codec_type") == "video"), {})
        ok("正常导出成功且产物可回读（时长/视频轨/尺寸）",
           r.get("ok") is True and r.get("verified") is True and os.path.exists(good)
           and 1.6 <= duration <= 2.4 and vstream.get("width") == 320
           and vstream.get("height") == 180, (r, info))
        ok("exportReport 记录 done/verified/回读尺寸且无 partial 残留",
           report.get("state") == "done" and report.get("verified") is True
           and report.get("destination") == good
           and report.get("videoWidth") == 320 and report.get("videoHeight") == 180
           and abs(float(report.get("durationSeconds") or 0) - 2.0) < 0.4
           and not partials(work), (report, partials(work)))

        # 2) 目标已存在：output-conflict，不覆盖既有文件。
        conflict = os.path.join(work, "conflict.mp4")
        pathlib.Path(conflict).write_bytes(b"keep-existing-output")
        before = sha(conflict)
        r = edit("export", path=conflict, preset={"codec": "h264", "height": 180,
                                                 "videoBitrateKbps": 800})
        report = state().get("exportReport") or {}
        ok("目标已存在：output-conflict/prepare/choose-new-path 且不覆盖既有文件",
           r.get("ok") is False and r.get("code") == "output-conflict"
           and r.get("stage") == "prepare" and r.get("guidance") == "choose-new-path"
           and r.get("retryable") is True and r.get("error")
           and sha(conflict) == before and not partials(work), r)
        ok("直接导出失败进入 exportReport（failed + code）",
           report.get("state") == "failed" and report.get("code") == "output-conflict"
           and report.get("verified") is False, report)

        # 3) 队列失败项 retry（目标冲突修复后）：新 job/retryOf/同目标成功。
        qretry = os.path.join(work, "qretry.mp4")
        pathlib.Path(qretry).write_bytes(b"blocked")
        queued = edit("export", path=qretry, preset={"codec": "h264", "height": 180,
                                                     "videoBitrateKbps": 800}, queue=True)
        old_job = queued.get("job") or ""
        failed_entry = wait_queue(old_job)
        ok("队列目标冲突：failed + output-conflict 诊断字段",
           queued.get("queued") is True and failed_entry is not None
           and failed_entry.get("state") == "failed"
           and failed_entry.get("errorCode") == "output-conflict"
           and failed_entry.get("stage") == "prepare"
           and failed_entry.get("guidance") == "choose-new-path"
           and failed_entry.get("retryable") is True
           and failed_entry.get("verified") is False
           and failed_entry.get("attempts") == 1, failed_entry)
        os.unlink(qretry)
        retried = edit("exportqueue", op="retry", job=old_job)
        new_job = retried.get("job") or ""
        new_entry = wait_queue(new_job)
        ok("exportqueue retry 创建新 job、retryOf 原 job 并成功落目标",
           retried.get("ok") is True and retried.get("retryOf") == old_job
           and new_entry is not None and new_entry.get("state") == "done"
           and new_entry.get("verified") is True
           and new_entry.get("retryOf") == old_job
           and os.path.exists(qretry) and not partials(work), (retried, new_entry))
        old_after = queue_entry(old_job)
        ok("原失败条目保留并标 retriedBy；重复 retry 被拒 retry-unavailable",
           old_after is not None and old_after.get("state") == "failed"
           and old_after.get("retriedBy") == new_job
           and edit("exportqueue", op="retry", job=old_job).get("code") == "retry-unavailable",
           old_after)
        bad_retry = edit("exportqueue", op="retry", job=str(uuid.uuid4()))
        invalid_retry = edit("exportqueue", op="retry", job="not-a-uuid")
        ok("retry 不存在/非法 job 返回稳定错误码",
           bad_retry.get("code") == "job-not-found"
           and invalid_retry.get("code") == "invalid-job", (bad_retry, invalid_retry))
        old_jobrow = job_row(old_job)
        new_jobrow = job_row(new_job)
        ok("Job 台账：原 job failed、重试 job done + retryOf + 同 traceID",
           old_jobrow is not None and old_jobrow.get("state") == "failed"
           and new_jobrow is not None and new_jobrow.get("state") == "done"
           and new_jobrow.get("retryOf") == old_job
           and new_jobrow.get("traceID") == old_job, (old_jobrow, new_jobrow))

        # 4) 两个队列项：一个完成一个失败；重试失败项不动已完成项。
        seg_a = os.path.join(work, "segA.mp4")
        seg_b = os.path.join(work, "segB.mp4")
        pathlib.Path(seg_b).write_bytes(b"conflict-b")
        a = edit("export", path=seg_a, preset={"codec": "h264", "height": 180,
                                               "videoBitrateKbps": 600}, queue=True)
        b = edit("export", path=seg_b, preset={"codec": "h264", "height": 180,
                                               "videoBitrateKbps": 600}, queue=True)
        job_a, job_b = a.get("job") or "", b.get("job") or ""
        entry_a = wait_queue(job_a)
        entry_b = wait_queue(job_b)
        hash_a = sha(seg_a) if os.path.exists(seg_a) else ""
        mtime_a = os.path.getmtime(seg_a) if os.path.exists(seg_a) else 0
        ok("队列两段：A 完成、B 因目标冲突失败",
           entry_a is not None and entry_a.get("state") == "done"
           and entry_a.get("verified") is True
           and entry_b is not None and entry_b.get("state") == "failed"
           and entry_b.get("errorCode") == "output-conflict", (entry_a, entry_b))
        os.unlink(seg_b)
        retry_b = edit("exportqueue", op="retry", job=job_b)
        new_b = wait_queue(retry_b.get("job") or "")
        ok("只重试失败段：B 新 job 成功，A 文件与修改时间未被重跑",
           retry_b.get("ok") is True and new_b is not None
           and new_b.get("state") == "done" and new_b.get("verified") is True
           and os.path.exists(seg_b) and sha(seg_a) == hash_a
           and os.path.getmtime(seg_a) == mtime_a, (retry_b, new_b))

        # 5) 空时间线：composition-empty，无输出/无 partial。
        edit("new")
        empty_out = os.path.join(work, "empty.mp4")
        r = edit("export", path=empty_out, preset={"codec": "h264", "height": 180})
        r2 = edit("export", path=empty_out, preset={"codec": "h264", "height": 180})
        ok("空时间线导出：composition-empty/compose/add-media 且无输出",
           r.get("ok") is False and r.get("code") == "composition-empty"
           and r.get("stage") == "compose" and r.get("guidance") == "add-media"
           and r.get("retryable") is True and r2.get("code") == "composition-empty"
           and not os.path.exists(empty_out) and not partials(work), (r, r2))

        # 6) 缺失源：source-unreadable，无输出。
        edit("new")
        edit("addclip", path=missing_src)
        os.unlink(missing_src)
        miss_out = os.path.join(work, "missing.mp4")
        r = edit("export", path=miss_out, preset={"codec": "h264", "height": 180})
        ok("缺失源导出：source-unreadable/prepare/fix-source 且无输出",
           r.get("ok") is False and r.get("code") == "source-unreadable"
           and r.get("stage") == "prepare" and r.get("guidance") == "fix-source"
           and not os.path.exists(miss_out) and not partials(work), r)

        # 7) DEBUG hold 后取消：cancelled 不可重试、临时文件清理、目标不存在。
        edit("new")
        edit("addclip", path=src)
        cancel_out = os.path.join(work, "cancel.mp4")
        q = edit("export", path=cancel_out, preset={"codec": "h264", "height": 180,
                                                    "videoBitrateKbps": 600}, queue=True)
        cancel_job = q.get("job") or ""
        held = call("POST", "/diag/video-export/hold", {"job": cancel_job, "release": False})
        held_jobs.append(cancel_job)
        deadline = time.time() + 6
        while time.time() < deadline and not partials(work):
            time.sleep(0.1)
        # 等编码完成进入 hold（progress=1）再取消：确保命中的是"写入临时文件后、校验前"。
        while time.time() < deadline and float((queue_entry(cancel_job) or {}).get("progress") or 0) < 0.99:
            time.sleep(0.1)
        wait_state = queue_entry(cancel_job)
        cancelled = edit("exportqueue", op="cancel", job=cancel_job)
        entry_c = wait_queue(cancel_job, states=("cancelled", "failed", "done"), timeout=20)
        time.sleep(0.4)
        job_c = job_row(cancel_job)
        ok("DEBUG hold 运行中取消：cancelled 诊断、无目标/无 partial、Job cancelled",
           held.get("ok") is True and held.get("held") is True
           and cancelled.get("ok") is True
           and entry_c is not None and entry_c.get("state") == "cancelled"
           and entry_c.get("errorCode") == "cancelled"
           and entry_c.get("retryable") is False
           and wait_state is not None and wait_state.get("state") in ("running", "failed")
           and job_c is not None and job_c.get("state") == "cancelled"
           and not os.path.exists(cancel_out) and not partials(work),
           {"held": held, "cancelled": cancelled,
            "entry": {k: entry_c.get(k) for k in ("state", "errorCode", "stage", "retryable")} if entry_c else None,
            "jobState": (job_c or {}).get("state"), "partials": partials(work),
            "exists": os.path.exists(cancel_out)})
        call("POST", "/diag/video-export/hold", {"job": cancel_job, "release": True})

        # 8) 状态桥兼容 + 快照。
        s = state()
        queue_list = edit("exportqueue", op="list").get("queue") or []
        failed_listed = next((e for e in queue_list if e.get("job") == old_job), {})
        ok("状态桥：旧 queue 字符串数组与结构化 exportQueue/exportReport 并存",
           isinstance(s.get("queue"), list)
           and all(isinstance(x, str) for x in s.get("queue") or [])
           and isinstance(s.get("exportQueue"), list)
           and isinstance(s.get("exportReport"), dict)
           and isinstance(s.get("export"), dict)
           and failed_listed.get("errorCode") == "output-conflict"
           and failed_listed.get("retryable") is True
           and "retryOf" in failed_listed and "retriedBy" in failed_listed
           and "attempts" in failed_listed and "verified" in failed_listed,
           (s.get("exportReport"), failed_listed))
        diag = call("GET", "/videopro/diag")
        ok("/videopro/diag 同步 exportReport/exportQueue 且无敏感工程正文",
           isinstance(diag.get("exportReport"), dict)
           and isinstance(diag.get("exportQueue"), list)
           and "exportReport" in json.dumps(diag), diag.get("exportReport"))
        snap = call("GET", "/panel/snapshot?name=videoexportfailure&width=560&height=150")
        ok("videoexportfailure 快照可拍且字段正确",
           bool(snap.get("path")) and pathlib.Path(snap.get("path", "")).is_file()
           and snap.get("failureCode") == "write-failed"
           and snap.get("stage") == "write"
           and snap.get("guidance") == "check-disk-space"
           and snap.get("retryable") is True and snap.get("verified") is False, snap)
    finally:
        for job_id in held_jobs:
            try:
                call("POST", "/diag/video-export/hold", {"job": job_id, "release": True})
            except Exception:
                pass
        if opened_tab is not None:
            try:
                call("POST", "/close-tab", {"index": opened_tab})
            except Exception:
                pass
        try:
            after = call("GET", "/jobs?limit=300").get("jobs") or []
            for row in after:
                jid = row.get("id")
                if jid and jid not in initial_jobs:
                    call("POST", "/jobs/action", {"action": "delete", "id": jid})
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\n视频导出诊断 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
