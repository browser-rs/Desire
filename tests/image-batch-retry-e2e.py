#!/usr/bin/env python3
"""ImagePro 批量修图 manifest / 取消 / 失败项补跑 / 回读 E2E（v0.9.33 I-05）。

覆盖：
- 正常 PNG/JPEG + 损坏图：Edited/manifest.json items/错误码/输出相对路径/attempts，源 SHA 不变，
  输出可解码且尺寸符合 longEdge，失败项无输出；
- 修复失败源后 /image/batch-edit/retry 只补 failed，done 输出 SHA/mtime 不变，新 Job retryOf/traceID，
  manifest .bak 存在且 done attempts 不变、failed attempts 递增；
- 无 failed 再 retry → no-failed-items；活动任务 → job-active；非批量 job → not-image-batch；
  坏 manifest/缺 manifest → manifest-invalid / manifest-missing；
- DEBUG hold 后 /jobs/cancel：已完成项保留、剩余 cancelled 无输出、Job cancelled、源不变；
- 无主体图抠图失败记录 cutout 错误码、无输出；
- 快照 imagebatchdetail；manifest 不含像素/敏感数据。

用法：python3 tests/image-batch-retry-e2e.py（bash tests/run-targeted.sh image-batch-retry）
前置：封闭实例（run-targeted 起）。不占前台。
"""
import hashlib
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
UUID_RE = re.compile(r"[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}")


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


def wait_job(job_id, states=("done", "failed", "cancelled"), timeout=60):
    deadline = time.time() + timeout
    row = None
    while time.time() < deadline:
        row = job_row(job_id)
        if row and row.get("state") in states:
            return row
        time.sleep(0.2)
    return row


def manifest_file(folder):
    return pathlib.Path(folder) / "Edited" / "manifest.json"


def read_manifest_file(folder):
    try:
        return json.loads(manifest_file(folder).read_text(encoding="utf-8"))
    except Exception:
        return {}


def wait_manifest_progress(folder, predicate, timeout=30):
    deadline = time.time() + timeout
    last = {}
    while time.time() < deadline:
        last = read_manifest_file(folder)
        if last and predicate(last):
            return last
        time.sleep(0.1)
    return last


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def dims(path):
    out = subprocess.run(["/usr/bin/sips", "-g", "format", "-g", "pixelWidth",
                          "-g", "pixelHeight", str(path)],
                         capture_output=True, text=True).stdout
    fmt = re.search(r"format:\s*(\S+)", out)
    w = re.search(r"pixelWidth:\s*(\d+)", out)
    h = re.search(r"pixelHeight:\s*(\d+)", out)
    return (int(w.group(1)) if w else 0, int(h.group(1)) if h else 0,
            fmt.group(1) if fmt else "")


def make_png(path, width=640, height=480, color="red"):
    subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi",
                    "-i", f"color=c={color}:s={width}x{height}", "-frames:v", "1",
                    "-y", str(path)], check=True)


def make_jpg(path, width=800, height=600, color="blue"):
    subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi",
                    "-i", f"color=c={color}:s={width}x{height}", "-frames:v", "1",
                    "-q:v", "2", "-y", str(path)], check=True)


def start_batch(ws, folder, format="png", **extra):
    rel = str(pathlib.Path(folder).relative_to(ws))
    args = {"folder": rel, "format": format, "recursive": True}
    args.update(extra)
    chain = call("POST", "/diag/tool-chain", {"steps": [{
        "tool": "batchEditImages", "args": args}]})
    text = chain.get("text") or ""
    ids = UUID_RE.findall(text)
    return chain, (ids[0] if ids else ""), text


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    ws_raw = call("GET", "/state").get("agentWorkspace") or ""
    if not ws_raw:
        print("✗ 没有 agentWorkspace")
        return 2
    ws = pathlib.Path(ws_raw)
    ws.mkdir(parents=True, exist_ok=True)
    tag = uuid.uuid4().hex[:6]
    root = ws / f"i05-e2e-{tag}"
    main_folder = root / "main"
    cancel_folder = root / "cancel"
    cut_folder = root / "cutout"
    for folder in (main_folder, cancel_folder, cut_folder):
        folder.mkdir(parents=True, exist_ok=True)
    jobs = []
    retries = []
    holds = []
    seeded = []
    try:
        # 夹具
        good1 = main_folder / "good1.png"
        good2 = main_folder / "good2.jpg"
        broken = main_folder / "broken.png"
        make_png(good1, 640, 480, "red")
        make_jpg(good2, 800, 600, "blue")
        broken.write_bytes(b"not a valid png")
        source_meta = {p.name: (sha(p), dims(p)) for p in (good1, good2, broken)}

        # ---------- 1) 初次批量：2 成功 + 1 损坏失败 ----------
        chain, job1, text = start_batch(ws, main_folder, format="png", longEdge=320)
        if job1:
            jobs.append(job1)
        ok("前置：工具链启动批量修图并返回 job id",
           chain.get("ok") is True and bool(job1), text[:240])
        row = wait_job(job1)
        ok("初次批量完成（部分成功 job done）", row is not None and row.get("state") == "done", row)
        mf = manifest_file(main_folder)
        ok("输出目录写入 Edited/manifest.json 且覆盖前留 .bak",
           mf.is_file() and (main_folder / "Edited" / "manifest.json.bak").is_file(),
           list((main_folder / "Edited").glob("*")) if (main_folder / "Edited").exists() else [])
        view = call("GET", f"/image/batch-edit/manifest?jobID={job1}")
        summary = view.get("summary") or {}
        items = view.get("items") or []
        by_source = {item.get("source"): item for item in items}
        ok("manifest 端点返回计数与逐项状态（相对路径/错误码/attempts）",
           view.get("ok") is True and summary.get("total") == 3
           and summary.get("done") == 2 and summary.get("failed") == 1
           and by_source.get("good1.png", {}).get("state") == "done"
           and by_source.get("good2.jpg", {}).get("state") == "done"
           and by_source.get("broken.png", {}).get("state") == "failed"
           and by_source.get("broken.png", {}).get("errorCode") == "load-failed"
           and by_source.get("good1.png", {}).get("attempts") == 1
           and by_source.get("broken.png", {}).get("attempts") == 1
           and all(not str(i.get("source", "")).startswith("/") for i in items)
           and "base64" not in json.dumps(view), view)
        ok("源文件 SHA/尺寸不变（只读）",
           all((sha(main_folder / name), dims(main_folder / name)) == meta
               for name, meta in source_meta.items()),
           {name: (sha(main_folder / name), dims(main_folder / name))
            for name in source_meta})
        out1 = main_folder / "Edited" / str(by_source.get("good1.png", {}).get("output") or "")
        out2 = main_folder / "Edited" / str(by_source.get("good2.jpg", {}).get("output") or "")
        ok("done 输出可解码且尺寸符合 longEdge=320、格式为 PNG",
           out1.is_file() and out2.is_file()
           and dims(out1) == (320, 240, "png") and dims(out2) == (320, 240, "png"),
           (str(out1), dims(out1), str(out2), dims(out2)))
        edited_files = sorted(p.name for p in (main_folder / "Edited").iterdir()) \
            if (main_folder / "Edited").exists() else []
        ok("失败项无输出；目录只含 2 张输出 + manifest/.bak",
           "broken.png" not in edited_files
           and sorted(n for n in edited_files if n.endswith(".png") and n != "broken.png")
               == sorted([out1.name, out2.name])
           and not any(".partial" in n for n in edited_files), edited_files)

        # ---------- 2) 修复失败源后局部重试 ----------
        out1_sha, out1_mtime = sha(out1), os.path.getmtime(out1)
        out2_sha, out2_mtime = sha(out2), os.path.getmtime(out2)
        shutil.copyfile(good1, broken)   # 修复失败源
        r = call("POST", "/image/batch-edit/retry", {"jobID": job1})
        job2 = r.get("jobID") or ""
        if job2:
            retries.append(job2)
        ok("retry 创建新 job（retryOf 原 job、retried=1、kept=2）",
           r.get("ok") is True and bool(job2) and job2 != job1
           and r.get("retryOf") == job1 and r.get("retried") == 1
           and r.get("kept") == 2, r)
        row2 = wait_job(job2)
        row1 = job_row(job1)
        ok("重试 Job retryOf/同 traceID 且完成；原 Job 保留",
           row2 is not None and row2.get("state") == "done"
           and row2.get("retryOf") == job1
           and row2.get("traceID") == row1.get("traceID")
           and row1 is not None and row1.get("state") == "done", (row1, row2))
        view2 = call("GET", f"/image/batch-edit/manifest?jobID={job1}")
        summary2 = view2.get("summary") or {}
        items2 = {i.get("source"): i for i in view2.get("items") or []}
        out3 = main_folder / "Edited" / str(items2.get("broken.png", {}).get("output") or "")
        ok("重试只补 failed：全部 done、done attempts 不变、failed attempts=2、新输出出现",
           summary2.get("done") == 3 and summary2.get("failed") == 0
           and items2.get("good1.png", {}).get("attempts") == 1
           and items2.get("good2.jpg", {}).get("attempts") == 1
           and items2.get("broken.png", {}).get("attempts") == 2
           and items2.get("broken.png", {}).get("state") == "done"
           and out3.is_file() and dims(out3) == (320, 240, "png"), (summary2, items2))
        ok("已完成输出 SHA/修改时间未变（不重跑 done）",
           sha(out1) == out1_sha and os.path.getmtime(out1) == out1_mtime
           and sha(out2) == out2_sha and os.path.getmtime(out2) == out2_mtime)
        again = call("POST", "/image/batch-edit/retry", {"jobID": job1})
        ok("无 failed 再 retry → no-failed-items",
           again.get("ok") is False and again.get("code") == "no-failed-items", again)

        # ---------- 3) 取消 + 活动任务拒绝重试 + 未知/非批量错误 ----------
        for i in range(3):
            make_png(cancel_folder / f"c{i}.png", 3000, 2000, "green")
        cancel_src = {p.name: sha(p) for p in cancel_folder.glob("*.png")}
        armed = call("POST", "/diag/image-batch-edit/hold", {"next": True})
        chain_c, job_c, text_c = start_batch(ws, cancel_folder, format="png", longEdge=160)
        if job_c:
            jobs.append(job_c)
            holds.append(job_c)
        first_done = wait_manifest_progress(
            cancel_folder,
            lambda m: sum(1 for i in m.get("items") or [] if i.get("state") == "done") >= 1,
            timeout=20)
        held = call("POST", "/diag/image-batch-edit/hold",
                    {"jobID": job_c, "release": False})
        active_retry = call("POST", "/image/batch-edit/retry", {"jobID": job_c})
        ok("活动批量 retry → job-active（不抢跑）",
           chain_c.get("ok") is True and armed.get("ok") is True
           and active_retry.get("ok") is False
           and active_retry.get("code") == "job-active", (chain_c, held, active_retry))
        cancel = call("POST", "/jobs/cancel", {"id": job_c})
        row_c = wait_job(job_c, states=("cancelled",), timeout=20)
        call("POST", "/diag/image-batch-edit/hold", {"jobID": job_c, "release": True})
        view_c = call("GET", f"/image/batch-edit/manifest?jobID={job_c}")
        summary_c = view_c.get("summary") or {}
        items_c = view_c.get("items") or []
        done_c = [i for i in items_c if i.get("state") == "done"]
        cancelled_c = [i for i in items_c if i.get("state") == "cancelled"]
        ok("hold 后 /jobs/cancel：Job cancelled、已完成项保留、剩余标 cancelled",
           cancel.get("ok") is True and row_c is not None and row_c.get("state") == "cancelled"
           and summary_c.get("total") == 3 and len(done_c) >= 1
           and len(done_c) + len(cancelled_c) == 3
           and all(i.get("errorCode") == "cancelled" for i in cancelled_c), (cancel, row_c, view_c))
        ok("取消后：已完成输出存在、被取消项无输出、源文件不变、无半成品",
           all((cancel_folder / "Edited" / str(i.get("output", ""))).is_file()
               for i in done_c if i.get("output"))
           and all(not (cancel_folder / "Edited" / str(i.get("output", ""))).is_file()
                   for i in cancelled_c if i.get("output"))
           and all(sha(cancel_folder / name) == h for name, h in cancel_src.items())
           and len(list((cancel_folder / "Edited").glob("*.png"))) == len(done_c),
           ([(i.get("source"), i.get("state"), i.get("output")) for i in items_c],
            sorted(p.name for p in (cancel_folder / "Edited").glob("*"))))
        no_fail = call("POST", "/image/batch-edit/retry", {"jobID": job_c})
        ok("取消后的任务无 failed → retry 返回 no-failed-items",
           no_fail.get("ok") is False and no_fail.get("code") == "no-failed-items", no_fail)

        seeded_job = call("POST", "/diag/jobs/seed",
                          {"title": f"other-{tag}", "kind": "office"})
        if seeded_job.get("ok"):
            seeded.append(seeded_job.get("id"))
        wrong_retry = call("POST", "/image/batch-edit/retry",
                           {"jobID": seeded_job.get("id")})
        wrong_view = call("GET", f"/image/batch-edit/manifest?jobID={seeded_job.get('id')}")
        unknown = call("POST", "/image/batch-edit/retry", {"jobID": str(uuid.uuid4())})
        malformed = call("POST", "/image/batch-edit/retry", {"jobID": "not-a-uuid"})
        ok("非批量 job / 未知 job / 坏参数返回稳定错误码",
           wrong_retry.get("code") == "not-image-batch"
           and wrong_view.get("code") == "not-image-batch"
           and unknown.get("code") == "invalid-job"
           and malformed.get("code") == "invalid-job",
           (wrong_retry, wrong_view, unknown, malformed))

        # ---------- 4) 坏 manifest / 缺 manifest ----------
        mf.write_text("{ broken json", encoding="utf-8")
        bad_view = call("GET", f"/image/batch-edit/manifest?jobID={job1}")
        bad_retry = call("POST", "/image/batch-edit/retry", {"jobID": job1})
        mf.unlink()
        missing_view = call("GET", f"/image/batch-edit/manifest?jobID={job1}")
        missing_retry = call("POST", "/image/batch-edit/retry", {"jobID": job1})
        ok("坏 manifest → manifest-invalid；缺 manifest → manifest-missing",
           bad_view.get("code") == "manifest-invalid"
           and bad_retry.get("code") == "manifest-invalid"
           and missing_view.get("code") == "manifest-missing"
           and missing_retry.get("code") == "manifest-missing",
           (bad_view, bad_retry, missing_view, missing_retry))

        # ---------- 5) 无主体图抠图：稳定记录 cutout 错误且无输出 ----------
        make_png(cut_folder / "flat.png", 320, 180, "black")
        chain_cut, job_cut, text_cut = start_batch(
            ws, cut_folder, format="png", cutout=True)
        if job_cut:
            jobs.append(job_cut)
        row_cut = wait_job(job_cut, timeout=45)
        cut_view = call("GET", f"/image/batch-edit/manifest?jobID={job_cut}")
        cut_items = cut_view.get("items") or []
        cut_codes = [i.get("errorCode") for i in cut_items]
        cut_outputs = list((cut_folder / "Edited").glob("*.png"))
        ok("无主体图抠图：不崩、失败记 cutout 错误码、无输出",
           chain_cut.get("ok") is True and row_cut is not None
           and row_cut.get("state") == "failed"
           and all(c in ("cutout-no-subject", "cutout-failed") for c in cut_codes if c)
           and len(cut_outputs) == 0, (row_cut, cut_view))

        # ---------- 6) 快照 ----------
        snap = call("GET", "/panel/snapshot?name=imagebatchdetail&width=560&height=150")
        ok("imagebatchdetail 快照可拍且字段正确",
           bool(snap.get("path")) and pathlib.Path(snap.get("path", "")).is_file()
           and snap.get("done") == 8 and snap.get("total") == 10
           and snap.get("failed") == 2 and snap.get("retryable") is True, snap)
    finally:
        for job_id in holds:
            try:
                call("POST", "/diag/image-batch-edit/hold", {"jobID": job_id, "release": True})
            except Exception:
                pass
        try:
            call("POST", "/diag/image-batch-edit/hold", {"clear": True})
        except Exception:
            pass
        for job_id in jobs + retries + seeded:
            if job_id:
                try:
                    call("POST", "/jobs/action", {"action": "delete", "id": job_id})
                except Exception:
                    pass
        shutil.rmtree(root, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\n图片批量修图 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
