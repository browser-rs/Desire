#!/usr/bin/env python3
"""视频批量逐项 manifest / 失败补跑 / 取消 E2E（v0.9.45 W-17）。

覆盖：
- 2 有效短片 + 1 损坏 mp4：Trimmed/manifest.json 逐项状态/错误码/相对路径/attempts，
  输出非空、失败项无输出、源 SHA 不变、manifest/桥无绝对路径；
- 修复失败源后 /video/batch/retry 只补 failed，done 输出 SHA/mtime 不变，新 Job retryOf/traceID，
  .bak 存在、done attempts 不变、failed attempts=2；无 failed 再 retry → no-failed-items；
- 活动任务 retry → job-active；DEBUG hold 后 /jobs/cancel：已完成保留、剩余 cancelled、
  无输出、Job cancelled、源不变；
- 全成功 audioOnly 批量记录 Audio/manifest.json 与 .m4a 输出；
- concat 记录合并输出且 retry 拒绝 concat-not-retryable 且零写；
- 非 videoBatch / 未知 job / 坏参数错误码；坏 manifest / 缺 manifest / 路径逃逸 /
  source-folder-mismatch；快照 videobatchdetail。

用法：python3 tests/video-batch-retry-e2e.py（bash tests/run-targeted.sh video-batch-retry）
前置：封闭实例（run-targeted 起）+ ffmpeg。不占前台。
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
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:420]}"))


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


def job_row(job_id):
    rows = call("GET", "/jobs?limit=300").get("jobs") or []
    return next((r for r in rows if str(r.get("id", "")).lower() == job_id.lower()), None)


def wait_job(job_id, states=("done", "failed", "cancelled"), timeout=90):
    deadline = time.time() + timeout
    row = None
    while time.time() < deadline:
        row = job_row(job_id)
        if row and row.get("state") in states:
            return row
        time.sleep(0.25)
    return row


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def mtime_ns(path):
    return os.stat(path).st_mtime_ns


def make_video(path: pathlib.Path, color: str, with_audio: bool = False):
    args = [
        FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
        "-f", "lavfi", "-i", f"color=c={color}:s=64x36:d=1:r=12",
    ]
    if with_audio:
        args += ["-f", "lavfi", "-i", "sine=frequency=440:duration=1"]
    args += ["-c:v", "libx264", "-pix_fmt", "yuv420p", "-g", "12"]
    if with_audio:
        args += ["-c:a", "aac", "-shortest"]
    args += [str(path)]
    made = subprocess.run(args, capture_output=True, text=True, timeout=120)
    return made.returncode == 0 and path.is_file(), made.stderr[-300:]


def manifest_file(folder, name="Trimmed"):
    return pathlib.Path(folder) / name / "manifest.json"


def read_manifest(folder, name="Trimmed"):
    try:
        return json.loads(manifest_file(folder, name).read_text(encoding="utf-8"))
    except Exception:
        return {}


def wait_manifest(folder, predicate, name="Trimmed", timeout=40):
    deadline = time.time() + timeout
    last = {}
    while time.time() < deadline:
        last = read_manifest(folder, name)
        if last and predicate(last):
            return last
        time.sleep(0.12)
    return last


def view_manifest(job_id):
    return call("GET", f"/video/batch/manifest?jobID={job_id}")


def start_batch(folder, **extra):
    body = {"folder": str(folder)}
    body.update(extra)
    return call("POST", "/video/batch", body)


def by_source(view):
    return {i.get("sourceRelativePath"): i for i in view.get("items") or []}


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    if not os.path.exists(FFMPEG):
        print("skip: ffmpeg unavailable")
        return 3
    ws_raw = call("GET", "/state").get("agentWorkspace") or instance_data_dir()
    ws = pathlib.Path(ws_raw)
    ws.mkdir(parents=True, exist_ok=True)
    tag = uuid.uuid4().hex[:6]
    work = pathlib.Path(tempfile.mkdtemp(prefix=f"w17-{tag}-", dir=str(ws)))
    main_folder = work / "main"
    cancel_folder = work / "cancel"
    audio_folder = work / "audio"
    concat_folder = work / "concat"
    for folder in (main_folder, cancel_folder, audio_folder, concat_folder):
        folder.mkdir(parents=True, exist_ok=True)
    jobs = []
    retries = []
    seeded = []
    holds = []
    main_real = None

    try:
        ok("四项封闭门", bool(startup.get("dataDir"))
           and startup.get("prefs") == "isolated"
           and startup.get("secrets") == "file"
           and startup.get("windowFrames") == "blocked", startup)

        # ---------- 夹具：2 有效 + 1 损坏 ----------
        good1 = main_folder / "a-good.mp4"
        good2 = main_folder / "b-good.mp4"
        broken = main_folder / "c-broken.mp4"
        made1, detail1 = make_video(good1, "red")
        made2, detail2 = make_video(good2, "blue")
        broken.write_bytes(b"not a valid mp4 file for batch manifest e2e")
        ok("生成 2 个有效短片 + 1 个损坏 mp4 夹具",
           made1 and made2 and good1.stat().st_size > 0 and good2.stat().st_size > 0,
           (detail1, detail2))
        if not (made1 and made2):
            return 1
        source_meta = {p.name: sha(p) for p in (good1, good2, broken)}

        # ---------- 1) 初次批量：2 成功 + 1 失败 ----------
        started = start_batch(main_folder, start=0, end=1)
        job1 = started.get("job") or ""
        if job1:
            jobs.append(job1)
        ok("前置：/video/batch 保持 ok/job/output 响应键",
           started.get("ok") is True and bool(job1)
           and str(started.get("output", "")).endswith("/Trimmed"), started)
        row1 = wait_job(job1)
        output_dir = pathlib.Path((row1 or {}).get("artifactURL") or "")
        mf = manifest_file(main_folder)
        ok("初次批量完成（部分成功 job failed，artifactURL=输出目录）",
           row1 is not None and row1.get("state") == "failed"
           and str(row1.get("artifactURL", "")) == str(main_folder / "Trimmed")
           and output_dir.is_dir(), (row1, output_dir))
        ok("输出目录写入 manifest.json 且覆盖前留 .bak",
           mf.is_file() and (main_folder / "Trimmed" / "manifest.json.bak").is_file(),
           sorted(p.name for p in (main_folder / "Trimmed").glob("*")))
        view = view_manifest(job1)
        summary = view.get("summary") or {}
        items = by_source(view)
        broken_code = items.get("c-broken.mp4", {}).get("errorCode")
        ok("manifest 端点返回计数与逐项状态/相对路径/attempts",
           view.get("ok") is True and view.get("mode") == "trim"
           and view.get("outputDirectoryName") == "Trimmed"
           and summary.get("total") == 3 and summary.get("done") == 2
           and summary.get("failed") == 1 and summary.get("retryableCount") == 1
           and items.get("a-good.mp4", {}).get("state") == "done"
           and items.get("b-good.mp4", {}).get("state") == "done"
           and items.get("c-broken.mp4", {}).get("state") == "failed"
           and broken_code in ("read-failed", "render-failed", "source-missing")
           and items.get("a-good.mp4", {}).get("attempts") == 1
           and items.get("c-broken.mp4", {}).get("attempts") == 1
           and all(not str(k).startswith("/") for k in items)
           and all(not str(i.get("outputRelativePath") or "").startswith("/")
                   for i in items.values()), view)
        out1 = output_dir / str(items.get("a-good.mp4", {}).get("outputRelativePath") or "")
        out2 = output_dir / str(items.get("b-good.mp4", {}).get("outputRelativePath") or "")
        ok("done 输出可读非空、失败项无输出、源文件 SHA 不变",
           out1.is_file() and out1.stat().st_size > 0
           and out2.is_file() and out2.stat().st_size > 0
           and not (output_dir / "c-broken-trimmed.mp4").exists()
           and all(sha(main_folder / n) == h for n, h in source_meta.items()),
           (out1.is_file(), out2.is_file(),
            sorted(p.name for p in output_dir.glob("*"))))
        manifest_text = mf.read_text(encoding="utf-8")
        ok("manifest 文件与桥 JSON 不含绝对路径/媒体内容",
           str(main_folder) not in manifest_text
           and str(main_folder) not in json.dumps(view)
           and manifest_text != "" and "sourceRelativePath" in manifest_text,
           manifest_text[:300])

        # ---------- 2) 修复失败源后只补 failed ----------
        out1_sha, out1_mtime = sha(out1), mtime_ns(out1)
        out2_sha, out2_mtime = sha(out2), mtime_ns(out2)
        shutil.copyfile(good1, broken)
        retry = call("POST", "/video/batch/retry", {"jobID": job1})
        job2 = retry.get("jobID") or ""
        if job2:
            retries.append(job2)
        ok("retry 创建新 job（retryOf 原 job、retried=1、kept=2）",
           retry.get("ok") is True and bool(job2) and job2 != job1
           and retry.get("retryOf") == job1 and retry.get("retried") == 1
           and retry.get("kept") == 2, retry)
        row2 = wait_job(job2)
        row1_after = job_row(job1)
        ok("重试 Job retryOf/同 traceID 且完成；原 Job 保留 failed",
           row2 is not None and row2.get("state") == "done"
           and row2.get("retryOf") == job1
           and row2.get("traceID") == (row1_after or {}).get("traceID")
           and row1_after is not None and row1_after.get("state") == "failed",
           (row1_after, row2))
        view2 = view_manifest(job1)
        summary2 = view2.get("summary") or {}
        items2 = by_source(view2)
        out3 = output_dir / str(items2.get("c-broken.mp4", {}).get("outputRelativePath") or "")
        ok("重试只补 failed：全部 done、done attempts 不变、failed attempts=2、新输出出现",
           summary2.get("done") == 3 and summary2.get("failed") == 0
           and summary2.get("retryableCount") == 0
           and items2.get("a-good.mp4", {}).get("attempts") == 1
           and items2.get("b-good.mp4", {}).get("attempts") == 1
           and items2.get("c-broken.mp4", {}).get("attempts") == 2
           and items2.get("c-broken.mp4", {}).get("state") == "done"
           and out3.is_file() and out3.stat().st_size > 0, (summary2, items2))
        ok("已完成输出 SHA/修改时间未变（不重跑 done）",
           sha(out1) == out1_sha and mtime_ns(out1) == out1_mtime
           and sha(out2) == out2_sha and mtime_ns(out2) == out2_mtime)
        ok("manifest .bak 存在且重试后不含绝对路径",
           (main_folder / "Trimmed" / "manifest.json.bak").is_file()
           and str(main_folder) not in mf.read_text(encoding="utf-8"))
        again = call("POST", "/video/batch/retry", {"jobID": job1})
        ok("无 failed 再 retry → no-failed-items（统一错误形状）",
           again.get("ok") is False and again.get("code") == "no-failed-items"
           and again.get("error") == "Error: no-failed-items", again)

        # ---------- 3) 全成功 audioOnly 批量 ----------
        audio_src = audio_folder / "tone.mp4"
        made_audio, detail_audio = make_video(audio_src, "green", with_audio=True)
        started_a = start_batch(audio_folder, start=0, end=1, audioOnly=True)
        job_a = started_a.get("job") or ""
        if job_a:
            jobs.append(job_a)
        row_a = wait_job(job_a)
        view_a = view_manifest(job_a)
        items_a = by_source(view_a)
        audio_out = audio_folder / "Audio" / str(
            items_a.get("tone.mp4", {}).get("outputRelativePath") or "")
        audio_man = manifest_file(audio_folder, "Audio")
        ok("audioOnly 批量：job done、Audio/manifest.json、.m4a 输出",
           made_audio and started_a.get("ok") is True and row_a is not None
           and row_a.get("state") == "done"
           and view_a.get("mode") == "audio"
           and view_a.get("outputDirectoryName") == "Audio"
           and audio_man.is_file()
           and items_a.get("tone.mp4", {}).get("state") == "done"
           and str(items_a.get("tone.mp4", {}).get("outputRelativePath") or "").endswith(".m4a")
           and audio_out.is_file() and audio_out.stat().st_size > 0,
           (detail_audio, row_a, view_a))

        # ---------- 4) 活动 retry 拒绝 + hold 取消 ----------
        for i in range(3):
            made_c, detail_c = make_video(cancel_folder / f"c{i}.mp4", "yellow")
            if not made_c:
                print("ffmpeg failed:", detail_c)
        cancel_meta = {p.name: sha(p) for p in cancel_folder.glob("*.mp4")}
        armed = call("POST", "/diag/video-batch/hold", {"op": "next"})
        started_c = start_batch(cancel_folder, start=0, end=1)
        job_c = started_c.get("job") or ""
        if job_c:
            jobs.append(job_c)
            holds.append(job_c)
        wait_manifest(cancel_folder, lambda m: sum(
            1 for i in m.get("items") or [] if i.get("state") == "done") >= 1, timeout=30)
        active_retry = call("POST", "/video/batch/retry", {"jobID": job_c})
        ok("活动批量 retry → job-active（不抢跑）",
           armed.get("ok") is True and started_c.get("ok") is True
           and active_retry.get("ok") is False
           and active_retry.get("code") == "job-active",
           (armed, started_c, active_retry))
        cancel = call("POST", "/jobs/cancel", {"id": job_c})
        row_c = wait_job(job_c, states=("cancelled",), timeout=30)
        call("POST", "/diag/video-batch/hold", {"op": "release", "jobID": job_c})
        call("POST", "/diag/video-batch/hold", {"op": "clear"})
        view_c = view_manifest(job_c)
        summary_c = view_c.get("summary") or {}
        items_c = view_c.get("items") or []
        done_c = [i for i in items_c if i.get("state") == "done"]
        cancelled_c = [i for i in items_c if i.get("state") == "cancelled"]
        c_out = pathlib.Path((row_c or {}).get("artifactURL") or "")
        ok("hold 后 /jobs/cancel：Job cancelled、已完成项保留、剩余标 cancelled",
           cancel.get("ok") is True and row_c is not None
           and row_c.get("state") == "cancelled"
           and summary_c.get("total") == 3 and len(done_c) >= 1
           and len(done_c) + len(cancelled_c) == 3
           and all(i.get("errorCode") == "cancelled" for i in cancelled_c),
           (cancel, row_c, view_c))
        ok("取消后：已完成输出存在、被取消项无输出、源文件不变",
           bool(str(c_out)) and c_out.is_dir()
           and all((c_out / str(i.get("outputRelativePath", ""))).is_file()
                   for i in done_c if i.get("outputRelativePath"))
           and all(not (c_out / str(i.get("outputRelativePath", ""))).is_file()
                   for i in cancelled_c if i.get("outputRelativePath"))
           and all(sha(cancel_folder / n) == h for n, h in cancel_meta.items())
           and len(list(c_out.glob("*.mp4"))) == len(done_c),
           ([(i.get("sourceRelativePath"), i.get("state"), i.get("outputRelativePath"))
             for i in items_c],
            sorted(p.name for p in c_out.glob("*")) if c_out.is_dir() else None))
        no_fail_c = call("POST", "/video/batch/retry", {"jobID": job_c})
        ok("取消后的任务无 failed → retry 返回 no-failed-items",
           no_fail_c.get("ok") is False and no_fail_c.get("code") == "no-failed-items",
           no_fail_c)

        # ---------- 5) concat 拒绝 retry ----------
        for name, color in [("k1.mp4", "white"), ("k2.mp4", "black")]:
            make_video(concat_folder / name, color)
        started_k = start_batch(concat_folder, start=0, end=1, concat=True)
        job_k = started_k.get("job") or ""
        if job_k:
            jobs.append(job_k)
        row_k = wait_job(job_k)
        view_k = view_manifest(job_k)
        k_out = concat_folder / "Merged" / "merged.mp4"
        k_manifest = manifest_file(concat_folder, "Merged")
        k_before = k_manifest.read_bytes() if k_manifest.is_file() else b""
        k_mtime = mtime_ns(k_out) if k_out.is_file() else 0
        concat_retry = call("POST", "/video/batch/retry", {"jobID": job_k})
        ok("concat 记录合并输出与逐源状态，retry 拒绝 concat-not-retryable 且零写",
           started_k.get("ok") is True and row_k is not None
           and row_k.get("state") == "done"
           and view_k.get("mode") == "concat"
           and view_k.get("concatOutputRelativePath") == "merged.mp4"
           and (view_k.get("summary") or {}).get("skipped") == 2
           and k_out.is_file() and k_out.stat().st_size > 0
           and concat_retry.get("ok") is False
           and concat_retry.get("code") == "concat-not-retryable"
           and k_manifest.read_bytes() == k_before
           and mtime_ns(k_out) == k_mtime,
           (row_k, view_k, concat_retry))

        # ---------- 6) 错误码 ----------
        seeded_job = call("POST", "/diag/jobs/seed",
                          {"title": f"w17-other-{tag}", "kind": "office"})
        if seeded_job.get("ok"):
            seeded.append(seeded_job.get("id"))
        wrong_retry = call("POST", "/video/batch/retry", {"jobID": seeded_job.get("id")})
        wrong_view = view_manifest(seeded_job.get("id"))
        unknown = call("POST", "/video/batch/retry", {"jobID": str(uuid.uuid4())})
        malformed = call("POST", "/video/batch/retry", {"jobID": "not-a-uuid"})
        missing_view = call("GET", "/video/batch/manifest")
        ok("非 videoBatch job / 未知 job / 坏参数返回稳定错误码",
           wrong_retry.get("code") == "not-video-batch"
           and wrong_view.get("code") == "not-video-batch"
           and unknown.get("code") == "invalid-job"
           and malformed.get("code") == "invalid-job"
           and missing_view.get("code") == "invalid-job",
           (wrong_retry, wrong_view, unknown, malformed, missing_view))

        # ---------- 7) 路径逃逸 / 源目录异常 / 坏 manifest ----------
        valid_text = mf.read_text(encoding="utf-8")
        tampered = json.loads(valid_text)
        if tampered.get("items"):
            tampered["items"][0]["sourceRelativePath"] = "../escape.mp4"
        mf.write_text(json.dumps(tampered), encoding="utf-8")
        escape_view = view_manifest(job1)
        escape_retry = call("POST", "/video/batch/retry", {"jobID": job1})
        mf.write_text(valid_text, encoding="utf-8")
        ok("路径逃逸 manifest → path-escape（零写）",
           escape_view.get("ok") is False and escape_view.get("code") == "path-escape"
           and escape_retry.get("ok") is False
           and escape_retry.get("code") == "path-escape",
           (escape_view, escape_retry))

        main_real = work / "main-real"
        main_folder.rename(main_real)
        main_folder.symlink_to(main_real, target_is_directory=True)
        mismatch = call("POST", "/video/batch/retry", {"jobID": job1})
        main_folder.unlink()
        main_real.rename(main_folder)
        main_real = None
        ok("源目录为 symlink → source-folder-mismatch",
           mismatch.get("ok") is False
           and mismatch.get("code") == "source-folder-mismatch", mismatch)

        mf.write_text("{ broken json", encoding="utf-8")
        bad_view = view_manifest(job1)
        bad_retry = call("POST", "/video/batch/retry", {"jobID": job1})
        mf.unlink()
        missing_view2 = view_manifest(job1)
        missing_retry = call("POST", "/video/batch/retry", {"jobID": job1})
        ok("坏 manifest → manifest-invalid；缺 manifest → manifest-missing",
           bad_view.get("code") == "manifest-invalid"
           and bad_retry.get("code") == "manifest-invalid"
           and missing_view2.get("code") == "manifest-missing"
           and missing_retry.get("code") == "manifest-missing",
           (bad_view, bad_retry, missing_view2, missing_retry))

        # ---------- 8) 快照 ----------
        snap = call("GET", "/panel/snapshot?name=videobatchdetail&width=560&height=200")
        ok("videobatchdetail 快照可拍且字段正确",
           bool(snap.get("path")) and pathlib.Path(snap.get("path", "")).is_file()
           and snap.get("done") == 3 and snap.get("total") == 5
           and snap.get("failed") == 2 and snap.get("retryable") is True, snap)
    finally:
        if main_real is not None and main_real.exists():
            try:
                if main_folder.is_symlink():
                    main_folder.unlink()
                if not main_folder.exists():
                    main_real.rename(main_folder)
            except Exception:
                pass
        if main_folder.is_symlink():
            try:
                main_folder.unlink()
            except Exception:
                pass
        for job_id in holds:
            try:
                call("POST", "/diag/video-batch/hold", {"op": "release", "jobID": job_id})
            except Exception:
                pass
        try:
            call("POST", "/diag/video-batch/hold", {"op": "clear"})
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
    print(f"\n视频批量 manifest E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
