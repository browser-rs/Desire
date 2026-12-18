#!/usr/bin/env python3
"""定时任务运行历史导出与保留清理 E2E（v0.9.40 W-12）。

覆盖：默认元数据导出（不含 prompt/context/output）、includeContent 脱敏+截断、筛选/无匹配、
output-exists/overwrite、cleanup preview 保护 queued/近期/最新、confirm 应用只删旧终态、
不改任务定义、快照。前置：封闭实例；仅 seed 数据；不启模型、不占前台。
"""
import datetime
import json
import pathlib
import shutil
import sys
import tempfile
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
          + ("" if cond or not detail else f" — {str(detail)[:400]}"), flush=True)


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


def runs_of(name):
    encoded = urllib.parse.quote(name)
    return call("GET", f"/agent/tasks/runs?name={encoded}&limit=100").get("runs") or []


def iso_days_ago(days):
    value = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(days=days)
    return value.replace(microsecond=0).isoformat().replace("+00:00", "Z")


def task_names():
    tasks = call("GET", "/agent/tasks").get("tasks") or []
    return {t.get("name") for t in tasks if isinstance(t, dict)}


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    data_dir = startup.get("dataDir") or instance_data_dir() or ""
    if startup.get("prefs") != "isolated" or not data_dir:
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    tag = uuid.uuid4().hex[:8]
    task_a = f"archive-a-{tag}"
    task_b = f"archive-b-{tag}"
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-w12-", dir=data_dir))
    secret = f"sk-{'a' * 24}"
    prompt_sentinel = f"PROMPT_SENTINEL_{tag}"
    context_sentinel = f"CONTEXT_SENTINEL_{tag}"
    output_sentinel = f"OUTPUT_SENTINEL_{tag}"
    long_output = output_sentinel + ("x" * 4500)
    run_ids = {}
    try:
        for task in (task_a, task_b):
            created = call("POST", "/agent/tasks/create", {
                "name": task, "prompt": f"prompt for {task}", "minutes": 30})
            ok(f"夹具：创建任务 {task[-4:]}",
               created.get("ok") is True or "error" not in created, created)

        def seed(key, task, success, status, at, **extra):
            body = {"name": task, "success": success, "status": status, "at": iso_days_ago(at)}
            body.update(extra)
            res = call("POST", "/agent/tasks/runs/seed", body)
            rid = res.get("id")
            run_ids[key] = rid
            return rid, res

        _, r1 = seed("a_old", task_a, True, "success", 120,
                     prompt=prompt_sentinel, context=context_sentinel,
                     output=output_sentinel)
        _, r2 = seed("a_old_fail", task_a, False, "failed", 110,
                     prompt=f"bad {secret}", context="ctx-fail", output=long_output,
                     error=f"boom {secret}")
        _, r3 = seed("a_recent", task_a, True, "success", 5, output="recent")
        _, r4 = seed("a_queued", task_a, None, "queued", 120)
        _, r5 = seed("b_old", task_b, True, "success", 120)
        ok("夹具：seed 5 条运行记录", all(run_ids.values()),
           (r1, r2, r3, r4, r5))
        initial_ids = {r.get("id") for r in runs_of(task_a)}
        ok("夹具：task_a 有 4 条历史且 pending queued 可见",
           len(initial_ids) == 4 and run_ids["a_queued"] in initial_ids, initial_ids)

        # 默认导出（元数据）
        out_meta = work / "meta.json"
        exported = call("POST", "/agent/tasks/runs/export", {
            "path": str(out_meta), "name": task_a})
        ok("默认导出成功并写文件", exported.get("ok") is True and out_meta.is_file(), exported)
        if out_meta.is_file():
            meta_text = out_meta.read_text(encoding="utf-8")
            data = json.loads(meta_text)
            ok("导出 schema/计数/筛选正确",
               data.get("schema") == "desire-task-runs/1"
               and data.get("includeContent") is False and data.get("count") == 4
               and (data.get("filters") or {}).get("name") == task_a, data.get("filters"))
            ok("默认导出不含 prompt/context/output 原文与键",
               prompt_sentinel not in meta_text and context_sentinel not in meta_text
               and output_sentinel not in meta_text
               and all("prompt" not in r for r in data.get("runs") or []))
            fail_row = next((r for r in data.get("runs") or []
                             if r.get("id") == run_ids["a_old_fail"]), {})
            ok("默认导出 error 已脱敏不含密钥哨兵",
               "[redacted]" in (fail_row.get("error") or "")
               and secret not in (fail_row.get("error") or ""), fail_row.get("error"))

        # includeContent：脱敏+截断
        out_content = work / "content.json"
        content_export = call("POST", "/agent/tasks/runs/export", {
            "path": str(out_content), "name": task_a, "includeContent": True})
        ok("includeContent 导出成功", content_export.get("ok") is True and out_content.is_file(),
           content_export)
        if out_content.is_file():
            ctext = out_content.read_text(encoding="utf-8")
            cdata = json.loads(ctext)
            c_fail = next((r for r in cdata.get("runs") or []
                           if r.get("id") == run_ids["a_old_fail"]), {})
            ok("includeContent 内容已脱敏（不含 sk- 原文且含 [redacted]）",
               secret not in ctext and "[redacted]" in (c_fail.get("prompt") or ""),
               c_fail.get("prompt"))
            ok("长 output 截断并标 contentTruncated",
               c_fail.get("contentTruncated") is True
               and (c_fail.get("output") or "").endswith("…")
               and len(c_fail.get("output") or "") == 4001,
               len(c_fail.get("output") or ""))
            ok("includeContent 保留普通 prompt/context",
               any(r.get("prompt") == prompt_sentinel and r.get("context") == context_sentinel
                   for r in cdata.get("runs") or []))

        # 输出已存在/overwrite/无匹配/非法参数
        meta_hash = out_meta.read_bytes()
        exists = call("POST", "/agent/tasks/runs/export", {
            "path": str(out_meta), "name": task_a})
        ok("输出已存在且未 overwrite → output-exists 且文件未改",
           exists.get("code") == "output-exists" and out_meta.read_bytes() == meta_hash,
           exists)
        overwritten = call("POST", "/agent/tasks/runs/export", {
            "path": str(out_meta), "name": task_a, "overwrite": True})
        ok("overwrite=true 可覆盖", overwritten.get("ok") is True, overwritten)
        no_match_path = work / "empty.json"
        no_match = call("POST", "/agent/tasks/runs/export", {
            "path": str(no_match_path), "name": "none-" + tag})
        ok("无匹配 → no-runs 且不写文件",
           no_match.get("code") == "no-runs" and not no_match_path.exists(), no_match)
        bad_from = call("POST", "/agent/tasks/runs/export", {
            "path": str(work / "bad.json"), "from": "not-a-date"})
        ok("非法 from → invalid-input", bad_from.get("code") == "invalid-input", bad_from)

        # cleanup preview
        preview = call("POST", "/agent/tasks/runs/cleanup/preview", {
            "name": task_a, "olderThanDays": 90, "keepLatestPerTask": 1})
        ok("清理预览成功并返回候选/统计",
           preview.get("ok") is True and preview.get("removedCount") == 1
           and preview.get("remainingCount") == 4
           and preview.get("protectedCount") == 3
           and preview.get("keptLatestCount") == 1, preview)
        cand_ids = [c.get("id") for c in (preview.get("candidates") or [])]
        ok("预览只包含最旧终态记录（保留最新候选）",
           cand_ids == [run_ids["a_old"]], cand_ids)
        ok("预览只读：runs 未变", {r.get("id") for r in runs_of(task_a)} == initial_ids)

        no_confirm = call("POST", "/agent/tasks/runs/cleanup", {
            "name": task_a, "olderThanDays": 90, "keepLatestPerTask": 1})
        ok("清理缺 confirm → confirm-required 且 runs 不变",
           no_confirm.get("code") == "confirm-required"
           and {r.get("id") for r in runs_of(task_a)} == initial_ids, no_confirm)
        empty_policy = call("POST", "/agent/tasks/runs/cleanup/preview", {})
        ok("空策略 → empty-policy", empty_policy.get("code") == "empty-policy", empty_policy)
        bad_keep = call("POST", "/agent/tasks/runs/cleanup/preview", {
            "olderThanDays": 30, "keepLatestPerTask": 0})
        ok("keepLatestPerTask=0 → invalid-input",
           bad_keep.get("code") == "invalid-input", bad_keep)

        cleaned = call("POST", "/agent/tasks/runs/cleanup", {
            "name": task_a, "olderThanDays": 90, "keepLatestPerTask": 1,
            "confirm": True})
        ok("确认清理成功删除 1 条最旧记录",
           cleaned.get("ok") is True and cleaned.get("removed") == 1
           and run_ids["a_old"] in (cleaned.get("removedIDs") or []), cleaned)
        after_ids = {r.get("id") for r in runs_of(task_a)}
        ok("只删旧终态：最新候选/近期/queued 均保留",
           after_ids == {run_ids["a_old_fail"], run_ids["a_recent"], run_ids["a_queued"]},
           after_ids)
        ok("其他任务记录未受影响",
           run_ids["b_old"] in {r.get("id") for r in runs_of(task_b)})
        names = task_names()
        ok("清理不改任务定义/配置",
           task_a in names and task_b in names, names)

        snap = call("GET", "/panel/snapshot?name=taskrunarchive")
        ok("taskrunarchive 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100, snap)
    finally:
        for task in (task_a, task_b):
            try:
                call("POST", "/agent/tasks/remove", {"name": task})
            except Exception:
                pass
        shutil.rmtree(work, ignore_errors=True)

    failed = [label for label, good in checks if not good]
    print(f"\n运行历史归档清理 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
