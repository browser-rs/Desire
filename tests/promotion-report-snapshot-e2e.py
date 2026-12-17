#!/usr/bin/env python3
"""运营周报冻结与可交付证据包 E2E（v0.9.37 P-09）。

覆盖：冻结快照（摘要/覆盖率/哈希/Markdown）→ 修改 Store 后冻结快照不变；
导出 report.md/report.json/manifest.json 并按字节/SHA-256 回读；覆盖拒绝；
非法周期/缺失 id；损坏快照跳过；删除；快照 PNG。
用法：python3 tests/promotion-report-snapshot-e2e.py（run-targeted promotion-report-snapshot）
前置：封闭实例。不占前台、不联网。
"""
import hashlib
import json
import os
import pathlib
import shutil
import sys
import tempfile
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


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    data_dir = instance_data_dir()
    if startup.get("prefs") != "isolated" or not data_dir:
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-p09-report-"))
    snapshot_ids = []
    post_ids = []
    goal_ids = []
    lesson_ids = []
    tag = f"p09-{int(time.time())}"
    corrupt = None
    try:
        goal = call("POST", "/promotion/goal", {
            "title": f"Report goal {tag}", "platforms": ["X"], "targetPosts": 5})
        if goal.get("goal") and goal["goal"].get("id"):
            goal_ids.append(goal["goal"]["id"])
        post = call("POST", "/promotion/post", {
            "platform": "X", "title": f"Report post {tag}",
            "body": "local fixture", "status": "published",
            "url": f"https://example.com/{tag}"})
        post_id = post.get("id")
        post_ids.append(post_id)
        ok("夹具：创建目标与已发帖子", bool(post_id), post)
        if not post_id:
            return 1
        metrics = call("POST", "/promotion/metrics", {
            "idOrURL": post_id, "views": 320, "likes": 12,
            "sourceKind": "manual", "sourceLabel": "dashboard",
            "observedAt": "2026-12-18T00:00:00Z",
            "windowStart": "2026-12-11T00:00:00Z",
            "windowEnd": "2026-12-18T00:00:00Z"})
        ok("夹具：记录带来源/窗口的指标", metrics.get("ok") is True, metrics)
        lesson = call("POST", "/promotion/lesson", {
            "text": f"Report lesson {tag}", "platform": "X"})
        if lesson.get("id"):
            lesson_ids.append(lesson["id"])

        frozen = call("POST", "/promotion/reports/freeze", {
            "periodDays": 7, "includeMarkdown": True})
        meta = frozen.get("snapshot") or {}
        sid = meta.get("id")
        ok("冻结周报：ok、id/周期/哈希/summary 返回",
           frozen.get("ok") is True and bool(sid)
           and meta.get("periodDays") == 7
           and len(meta.get("contentSHA256") or "") == 64
           and (meta.get("summary") or {}).get("publishedInPeriod", 0) >= 1
           and "markdown" in frozen and len(frozen.get("markdown") or "") > 20, frozen)
        if not sid:
            return 1
        snapshot_ids.append(sid)
        snap_path = pathlib.Path(data_dir) / "promotion" / "reportSnapshots" / f"{sid}.json"
        ok("快照文件落盘且可读", snap_path.is_file(), str(snap_path))
        if not snap_path.is_file():
            return 1
        snap_bytes = snap_path.read_bytes()
        snap_sha = hashlib.sha256(snap_bytes).hexdigest()
        try:
            stored = json.loads(snap_bytes.decode("utf-8"))
        except Exception:
            stored = {}
        ok("快照文件自身 schema/id/内容哈希与 summary 一致",
           stored.get("schemaVersion") == 1
           and stored.get("id") == sid
           and stored.get("contentSHA256") == meta.get("contentSHA256")
           and stored.get("periodDays") == 7
           and len(stored.get("markdownSHA256") or "") == 64, stored)

        detail = call("GET", f"/promotion/reports/detail?id={sid}")
        detail_snap = detail.get("snapshot") or {}
        markdown = detail_snap.get("markdown") or ""
        ok("详情返回同一冻结 Markdown/摘要/覆盖率",
           detail.get("ok") is True and markdown == frozen.get("markdown")
           and detail_snap.get("contentSHA256") == meta.get("contentSHA256")
           and len(detail_snap.get("markdownSHA256") or "") == 64
           and len(detail_snap.get("coverage") or []) == 3
           and "指标口径与覆盖" in markdown, detail)

        listing = call("GET", "/promotion/reports")
        ok("快照列表包含该快照",
           listing.get("ok") is True
           and any(item.get("id") == sid for item in listing.get("snapshots") or []), listing)

        # 修改 Store 后再生成 live report；冻结快照与磁盘字节必须保持不变。
        call("POST", "/promotion/metrics", {
            "idOrURL": post_id, "views": 999, "likes": 99,
            "sourceKind": "manual", "observedAt": "2026-12-19T00:00:00Z",
            "windowStart": "2026-12-11T00:00:00Z",
            "windowEnd": "2026-12-18T00:00:00Z"})
        other = call("POST", "/promotion/post", {
            "platform": "掘金", "title": f"Later post {tag}",
            "body": "later", "status": "published",
            "url": f"https://example.com/{tag}/later"})
        if other.get("id"):
            post_ids.append(other["id"])
        live = call("GET", "/promotion/report?periodDays=7").get("markdown") or ""
        again = call("GET", f"/promotion/reports/detail?id={sid}").get("snapshot") or {}
        ok("Store 变更后 live 报告变化，但冻结快照 Markdown/哈希/文件字节不变",
           live != markdown and again.get("markdown") == markdown
           and again.get("contentSHA256") == meta.get("contentSHA256")
           and snap_path.read_bytes() == snap_bytes
           and hashlib.sha256(snap_path.read_bytes()).hexdigest() == snap_sha,
           (len(live), len(markdown)))

        # 导出交付包（避开秒边界以稳定测 output-exists）
        while time.time() % 1 > 0.2:
            time.sleep(0.03)
        exported = call("POST", "/promotion/reports/export", {
            "id": sid, "directory": str(work)})
        folder = pathlib.Path(exported.get("folderPath") or "")
        manifest_path = pathlib.Path(exported.get("manifestPath") or "")
        ok("导出交付包：创建目录、manifest/report.md/report.json",
           exported.get("ok") is True and folder.is_dir()
           and manifest_path.is_file()
           and (folder / "report.md").is_file()
           and (folder / "report.json").is_file(), exported)
        if manifest_path.is_file():
            manifest = json.loads(manifest_path.read_text())
            files = {f.get("path"): f for f in manifest.get("files") or []}
            md = folder / "report.md"
            js = folder / "report.json"
            rep_json = json.loads(js.read_text())
            ok("manifest 记录每文件字节/SHA-256 且与磁盘一致",
               manifest.get("schema") == "promotion-report-pack/1"
               and manifest.get("snapshotID") == sid
               and manifest.get("snapshotContentSHA256") == meta.get("contentSHA256")
               and files.get("report.md", {}).get("bytes") == md.stat().st_size
               and files.get("report.md", {}).get("sha256") == sha(md)
               and files.get("report.json", {}).get("bytes") == js.stat().st_size
               and files.get("report.json", {}).get("sha256") == sha(js)
               and md.read_text() == markdown
               and rep_json.get("markdown") == markdown
               and rep_json.get("contentSHA256") == meta.get("contentSHA256"), manifest)
        else:
            ok("manifest 可读", False)
        again_export = call("POST", "/promotion/reports/export", {
            "id": sid, "directory": str(work)})
        ok("同一秒重复导出到同一目标 → output-exists（不覆盖）",
           again_export.get("ok") is False and again_export.get("code") == "output-exists",
           again_export)

        bad_period = call("POST", "/promotion/reports/freeze", {"periodDays": 0})
        missing_id = call("GET", "/promotion/reports/detail?id=00000000-0000-4000-8000-000000000000")
        bad_id = call("GET", "/promotion/reports/detail?id=not-a-uuid")
        ok("非法周期/不存在快照/非法 id 返回稳定错误码",
           bad_period.get("code") == "invalid-period"
           and missing_id.get("code") == "report-not-found"
           and bad_id.get("code") == "invalid-input",
           (bad_period, missing_id, bad_id))

        corrupt = pathlib.Path(data_dir) / "promotion" / "reportSnapshots" / "bad-corrupt.json"
        corrupt.parent.mkdir(parents=True, exist_ok=True)
        corrupt.write_text("{not valid json")
        after_corrupt = call("GET", "/promotion/reports")
        ok("损坏快照文件被列表跳过并记 invalidCount",
           after_corrupt.get("ok") is True and after_corrupt.get("invalidCount", 0) >= 1
           and any(item.get("id") == sid for item in after_corrupt.get("snapshots") or []),
           after_corrupt)

        deleted = call("POST", "/promotion/reports/delete", {"id": sid})
        ok("删除快照后文件消失、导出包仍保留",
           deleted.get("ok") is True and not snap_path.exists()
           and folder.is_dir() and manifest_path.is_file(), deleted)
        snapshot_ids.remove(sid)
        gone = call("GET", f"/promotion/reports/detail?id={sid}")
        ok("删除后详情 report-not-found", gone.get("code") == "report-not-found", gone)

        snap = call("GET", "/panel/snapshot?name=promotionreportsnapshot")
        ok("promotionreportsnapshot 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", ""))
           and os.path.getsize(snap.get("path", "")) > 1000, snap)
    finally:
        if corrupt:
            try:
                corrupt.unlink()
            except Exception:
                pass
        for sid in snapshot_ids:
            call("POST", "/promotion/reports/delete", {"id": sid})
        for pid in post_ids:
            if pid:
                call("POST", "/promotion/post/remove", {"id": pid})
        for gid in goal_ids:
            call("POST", "/promotion/goal/remove", {"id": gid})
        for lid in lesson_ids:
            call("POST", "/promotion/lesson/remove", {"id": lid})
        shutil.rmtree(work, ignore_errors=True)
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
