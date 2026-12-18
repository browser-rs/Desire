#!/usr/bin/env python3
"""VideoPro 缺失素材批量重链预检与应用 E2E（v0.9.39 V-11）。

覆盖：真实小媒体工程保存/移走源 → preview 匹配（唯一/同名多候选/不可读/缺失/隐藏目录/深度）；
preview 只读不改状态；非法目录错误；apply 全量校验（源/目标/大小/类型/冲突/原子性）；
合法批次一次更新 sources + clips 引用并保留 source id/顺序/片段效果；一次 undo 回退；
源素材字节不变；videorelink 快照 PNG。
前置：封闭实例 + ffmpeg。不占前台、不联网。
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
import urllib.parse
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:400]}"), flush=True)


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


def vedit(body, timeout=180):
    return call("POST", "/video/edit", body, timeout=timeout)


def sha(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def wait_until(fn, timeout=30):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            value = fn()
            if value:
                return value
        except Exception:
            pass
        time.sleep(0.25)
    return None


def make_video(path: pathlib.Path, color: str, duration: float = 1.0):
    path.parent.mkdir(parents=True, exist_ok=True)
    made = subprocess.run([
        FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
        "-f", "lavfi", "-i", f"color=c={color}:s=64x36:d={duration}:r=12",
        "-c:v", "libx264", "-pix_fmt", "yuv420p", "-g", "12", str(path),
    ], capture_output=True, text=True, timeout=120)
    return made.returncode == 0 and path.is_file(), made.stderr[-300:]


def source_row(state, name):
    return next((s for s in (state.get("sources") or []) if s.get("name") == name), None)


def source_paths_map(state):
    return {s.get("name"): s.get("path") for s in (state.get("sources") or [])}


def source_missing_map(state):
    return {s.get("name"): s.get("missing") for s in (state.get("sources") or [])}


def project_clip_urls(project_path: pathlib.Path):
    data = json.loads(project_path.read_text())
    out = {}
    for track in data.get("tracks") or []:
        for clip in track.get("clips") or []:
            raw = clip.get("sourceURL")
            if raw:
                if isinstance(raw, str) and raw.startswith("file://"):
                    raw = urllib.parse.unquote(urllib.parse.urlparse(raw).path)
                out[clip.get("label") or ""] = raw
    return out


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
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-v11-relink-", dir=instance_data_dir()))
    orig = work / "original"
    found = work / "found"
    editor_tab = None
    try:
        ok("四项封闭门", startup.get("dataDir") and startup.get("prefs") == "isolated"
           and startup.get("secrets") == "file" and startup.get("windowFrames") == "blocked")

        names_colors = [
            ("matched.mp4", "red", 1.0),
            ("unique.mp4", "green", 1.5),
            ("pick.mp4", "blue", 1.0),
            ("bad.mp4", "yellow", 1.0),
            ("missing.mp4", "purple", 1.0),
            ("stay.mp4", "orange", 1.0),
        ]
        made_all = True
        for name, color, duration in names_colors:
            good, detail = make_video(orig / name, color, duration)
            if not good:
                made_all = False
                print("ffmpeg failed:", name, detail)
        ok("生成 6 条小媒体夹具", made_all and all((orig / n).is_file() for n, _, _ in names_colors))

        opened = call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        editor_tab = opened.get("index")
        state = {}
        deadline = time.time() + 25
        while time.time() < deadline:
            state = vedit({"action": "state"})
            if state.get("ok") is True:
                break
            time.sleep(0.3)
        ok("VideoPro 编辑器就绪", state.get("ok") is True, state)
        if state.get("ok") is not True:
            return 1
        vedit({"action": "new"})
        for name, _, _ in names_colors:
            vedit({"action": "addclip", "path": str(orig / name)})
        rows = wait_until(lambda: (lambda s: s if len(s.get("sources") or []) >= 6
                                   and all((r.get("duration") or 0) > 0
                                           and r.get("fileSizeBytes")
                                           for r in (s.get("sources") or [])) else None)(
            vedit({"action": "state"})))
        ok("加入 6 条素材并记录 duration/fileSizeBytes",
           bool(rows) and len(rows.get("sources") or []) == 6, rows.get("sources") if rows else None)
        if not rows:
            return 1
        size_by_name = {r["name"]: int(r["fileSizeBytes"]) for r in rows["sources"]}
        ok("fileSizeBytes 与磁盘文件大小一致",
           all(size_by_name.get(n) == (orig / n).stat().st_size for n, _, _ in names_colors),
           size_by_name)

        st = vedit({"action": "state"})
        pick_clip = next((c for c in st.get("clips") or []
                          if c.get("label") == "pick.mp4"), None)
        ok("找到 pick 片段", pick_clip is not None, st.get("clips"))
        if not pick_clip:
            return 1
        set_res = vedit({"action": "setclip", "id": pick_clip["id"],
                         "speed": 1.25, "volume": 0.6, "fadeIn": 0.2})
        st = vedit({"action": "state"})
        pick_before = next((c for c in st.get("clips") or []
                            if c.get("id") == pick_clip["id"]), {})
        effect_keys = ("start", "duration", "sourceStart", "speed", "volume",
                       "fadeIn", "fadeOut", "quarterTurns")
        pick_effect = {k: pick_before.get(k) for k in effect_keys}
        ok("设置 pick 片段速度/音量/淡入效果",
           set_res.get("ok") is True and pick_effect["speed"] == 1.25
           and pick_effect["volume"] == 0.6 and pick_effect["fadeIn"] == 0.2,
           (set_res, pick_effect))

        saved = work / "relink.dtl"
        save_res = vedit({"action": "save", "path": str(saved)})
        saved_project = json.loads(saved.read_text()) if saved.is_file() else {}
        saved_sources = saved_project.get("sources") or []
        ok("保存工程：SourceRef 含 fileSizeBytes",
           save_res.get("ok") is True and len(saved_sources) == 6
           and all(s.get("fileSizeBytes") == (orig / s.get("displayName")).stat().st_size
                   for s in saved_sources if (orig / s.get("displayName")).exists()),
           saved_sources)

        # 准备候选目录：唯一/嵌套/同名多候选/不可读/缺失/隐藏/超深（从原素材复制保证 size 一致）。
        (found / "day1").mkdir(parents=True)
        (found / "day2").mkdir(parents=True)
        (found / "sub" / "dir").mkdir(parents=True)
        (found / ".hidden").mkdir(parents=True)
        (found / "a" / "b" / "c" / "d").mkdir(parents=True)
        # 2 个同名同内容候选 → size/metadata 均相同 → ambiguous
        shutil.copy2(orig / "pick.mp4", found / "day1" / "pick.mp4")
        shutil.copy2(orig / "pick.mp4", found / "day2" / "pick.mp4")
        shutil.copy2(orig / "matched.mp4", found / "matched.mp4")
        shutil.copy2(orig / "unique.mp4", found / "sub" / "dir" / "unique.mp4")
        shutil.copy2(found / "sub" / "dir" / "unique.mp4", found / ".hidden" / "unique.mp4")
        shutil.copy2(found / "sub" / "dir" / "unique.mp4", found / "a" / "b" / "c" / "d" / "missing.mp4")
        (found / "bad.mp4").write_bytes(b"this is not a playable video file")
        (found / "notes.txt").write_text("x", encoding="utf-8")
        shutil.copy2(found / "sub" / "dir" / "unique.mp4", found / "notmedia.bin")
        found_hashes = {str(p): sha(p) for p in found.rglob("*") if p.is_file()}

        # 移走原素材（除 stay），重开工程 → 5 条 missing。
        for name, _, _ in names_colors:
            if name != "stay.mp4":
                (orig / name).unlink()
        vedit({"action": "new"})
        load_res = vedit({"action": "load", "path": str(saved)})
        st = vedit({"action": "state"})
        sources = st.get("sources") or []
        ok("重开工程：5 条标 Missing、stay 保留",
           load_res.get("ok") is True and len(sources) == 6
           and sum(1 for s in sources if s.get("missing") is True) == 5
           and source_row(st, "stay.mp4") and source_row(st, "stay.mp4").get("missing") is False,
           sources)
        pre_order = [s.get("name") for s in sources]
        pre_ids = {s.get("name"): s.get("id") for s in sources}
        pre_paths = source_paths_map(st)
        ok("加载后每条 source 有稳定 id/旧路径",
           all(pre_ids.values()) and pre_paths.get("matched.mp4") == str(orig / "matched.mp4")
           and pre_paths.get("stay.mp4") == str(orig / "stay.mp4"),
           (pre_ids, pre_paths))

        preview = call("POST", "/video/project/relink/preview", {"folder": str(found)})
        items = {row.get("displayName"): row for row in (preview.get("items") or [])}
        ok("preview 返回 6 条请求计数与目录扫描数",
           preview.get("ok") is True and preview.get("missingCount") == 5
           and preview.get("scannedCount", 0) >= 6 and preview.get("truncated") is False
           and len(items) == 5, preview)
        matched_row = items.get("matched.mp4") or {}
        ok("唯一同名按 size 匹配 matched.mp4",
           matched_row.get("status") == "matched"
           and matched_row.get("reason") == "same-name+size"
           and matched_row.get("candidatePath") == str(found / "matched.mp4"), matched_row)
        unique_row = items.get("unique.mp4") or {}
        ok("递归子目录找到 unique.mp4（隐藏目录/超深文件不参与）",
           unique_row.get("status") == "matched"
           and unique_row.get("candidatePath") == str(found / "sub" / "dir" / "unique.mp4"),
           unique_row)
        pick_row = items.get("pick.mp4") or {}
        pick_paths = sorted(c.get("path") for c in (pick_row.get("candidates") or []))
        ok("同名同大小多候选 → ambiguous 列出 2 个候选",
           pick_row.get("status") == "ambiguous"
           and pick_paths == sorted([str(found / "day1" / "pick.mp4"),
                                     str(found / "day2" / "pick.mp4")]), pick_row)
        bad_row = items.get("bad.mp4") or {}
        ok("不可读同名候选 → unreadable", bad_row.get("status") == "unreadable", bad_row)
        missing_row = items.get("missing.mp4") or {}
        ok("无候选且超深文件不计 → missing", missing_row.get("status") == "missing", missing_row)
        st_after_preview = vedit({"action": "state"})
        ok("preview 只读：sources 仍全部缺失/路径不变",
           source_paths_map(st_after_preview) == pre_paths
           and sum(1 for s in st_after_preview.get("sources") or []
                   if s.get("missing") is True) == 5, st_after_preview.get("sources"))

        no_dir = call("POST", "/video/project/relink/preview",
                      {"folder": str(work / "does-not-exist")})
        not_dir = call("POST", "/video/project/relink/preview",
                       {"folder": str(orig / "stay.mp4")})
        bad_session = call("POST", "/video/project/relink/preview",
                           {"folder": str(found), "session": "00000000-0000-4000-8000-000000000000"})
        ok("preview 错误码 folder-not-found / not-directory / no-session",
           no_dir.get("code") == "folder-not-found"
           and not_dir.get("code") == "not-directory"
           and bad_session.get("code") == "no-session", (no_dir, not_dir, bad_session))

        # apply 错误路径（全部必须零修改）
        matched_id = pre_ids["matched.mp4"]
        unique_id = pre_ids["unique.mp4"]
        pick_id = pre_ids["pick.mp4"]
        stay_id = pre_ids["stay.mp4"]
        bad_id = pre_ids["bad.mp4"]
        missing_id = pre_ids["missing.mp4"]
        unmatched = "/unmatched/clip.mp4"

        def apply(mappings):
            return call("POST", "/video/project/relink/apply", {"mappings": mappings})

        e_not_found = apply([{"id": "11111111-1111-4111-8111-111111111111",
                              "newPath": str(found / "matched.mp4")}])
        e_not_missing = apply([{"id": stay_id, "newPath": str(orig / "stay.mp4")}])
        e_missing_target = apply([{"id": unique_id, "newPath": str(found / "nope.mp4")}])
        e_size = apply([{"id": unique_id, "newPath": str(found / "notes.txt")}])
        e_not_media = apply([{"id": unique_id, "newPath": str(found / "notmedia.bin")}])
        e_invalid_dir = apply([{"id": unique_id, "newPath": str(found / "day1")}])
        e_conflict = apply([{"id": matched_id, "newPath": str(found / "matched.mp4")},
                            {"id": pick_id, "newPath": str(found / "matched.mp4")}])
        e_empty = apply([])
        e_bad_shape = call("POST", "/video/project/relink/apply",
                           {"mappings": [{"id": "not-a-uuid", "newPath": unmatched}]})
        ok("错误码 source-not-found / source-not-missing",
           e_not_found.get("code") == "source-not-found"
           and e_not_missing.get("code") == "source-not-missing",
           (e_not_found, e_not_missing))
        ok("错误码 candidate-missing / size-mismatch / not-media / candidate-invalid",
           e_missing_target.get("code") == "candidate-missing"
           and e_size.get("code") == "size-mismatch"
           and e_not_media.get("code") == "not-media"
           and e_invalid_dir.get("code") == "candidate-invalid",
           (e_missing_target, e_size, e_not_media, e_invalid_dir))
        ok("错误码 mapping-conflict / invalid-input",
           e_conflict.get("code") == "mapping-conflict"
           and e_empty.get("code") == "invalid-input"
           and e_bad_shape.get("code") == "invalid-input",
           (e_conflict, e_empty, e_bad_shape))

        # 原子性：一合法一非法 → 整批拒绝，状态零修改。
        mixed = apply([{"id": matched_id, "newPath": str(found / "matched.mp4")},
                       {"id": unique_id, "newPath": str(found / "nope.mp4")}])
        st_after_errors = vedit({"action": "state"})
        ok("混合合法/非法批次整批拒绝且 sources 状态不变",
           mixed.get("code") == "candidate-missing"
           and source_paths_map(st_after_errors) == pre_paths
           and [s.get("name") for s in st_after_errors.get("sources") or []] == pre_order
           and sum(1 for s in st_after_errors.get("sources") or []
                   if s.get("missing") is True) == 5,
           (mixed, st_after_errors.get("sources")))

        # 合法批次：matched + unique + ambiguous 选择 day1 → 3 条。
        applied = apply([
            {"id": matched_id, "newPath": str(found / "matched.mp4")},
            {"id": unique_id, "newPath": str(found / "sub" / "dir" / "unique.mp4")},
            {"id": pick_id, "newPath": str(found / "day1" / "pick.mp4")},
        ])
        ok("应用 3 条映射成功 appliedCount=3",
           applied.get("ok") is True and applied.get("appliedCount") == 3, applied)
        st2 = vedit({"action": "state"})
        sources2 = st2.get("sources") or []
        ok("应用后 source id/顺序保留、3 条已恢复、2 条仍缺失、stay 不变",
           [s.get("name") for s in sources2] == pre_order
           and [s.get("id") for s in sources2] == [pre_ids[n] for n in pre_order]
           and source_row(st2, "matched.mp4").get("path") == str(found / "matched.mp4")
           and source_row(st2, "unique.mp4").get("path") == str(found / "sub" / "dir" / "unique.mp4")
           and source_row(st2, "pick.mp4").get("path") == str(found / "day1" / "pick.mp4")
           and all(source_row(st2, n).get("missing") is False
                   for n in ("matched.mp4", "unique.mp4", "pick.mp4", "stay.mp4"))
           and source_row(st2, "bad.mp4").get("missing") is True
           and source_row(st2, "missing.mp4").get("missing") is True,
           sources2)
        pick_after = next((c for c in st2.get("clips") or []
                           if c.get("id") == pick_clip["id"]), {})
        ok("应用后片段时长/速度/音量/淡入保持不变",
           all(pick_after.get(k) == v for k, v in pick_effect.items()),
           (pick_effect, pick_after))

        after_save = work / "after.dtl"
        after_save_res = vedit({"action": "save", "path": str(after_save)})
        after_project = json.loads(after_save.read_text()) if after_save.is_file() else {}
        clip_urls = project_clip_urls(after_save) if after_save.is_file() else {}
        ok("保存工程：clips.sourceURL 全部指向新路径、未解析的保持旧路径",
           after_save_res.get("ok") is True
           and clip_urls.get("matched.mp4") == str(found / "matched.mp4")
           and clip_urls.get("unique.mp4") == str(found / "sub" / "dir" / "unique.mp4")
           and clip_urls.get("pick.mp4") == str(found / "day1" / "pick.mp4")
           and clip_urls.get("bad.mp4") == str(orig / "bad.mp4")
           and clip_urls.get("missing.mp4") == str(orig / "missing.mp4")
           and clip_urls.get("stay.mp4") == str(orig / "stay.mp4"),
           (clip_urls, after_save_res))
        after_sources = {s.get("displayName"): s for s in (after_project.get("sources") or [])}
        ok("保存工程：SourceRef 路径/大小已更新",
           after_sources.get("matched.mp4", {}).get("path") == str(found / "matched.mp4")
           and after_sources.get("pick.mp4", {}).get("path") == str(found / "day1" / "pick.mp4")
           and after_sources.get("pick.mp4", {}).get("fileSizeBytes")
           == (found / "day1" / "pick.mp4").stat().st_size, after_sources)

        # 源素材未被移动/修改
        ok("重链不修改候选素材字节",
           all(sha(pathlib.Path(p)) == h for p, h in found_hashes.items())
           and all((found / n).is_file() for n in ("matched.mp4", "sub/dir/unique.mp4",
                                                    "day1/pick.mp4")))

        again = apply([{"id": matched_id, "newPath": str(found / "matched.mp4")}])
        ok("已恢复源再次映射 → source-not-missing", again.get("code") == "source-not-missing",
           again)

        # 一次 undo：sources 与 project clips 都回退到旧引用。
        undo_res = vedit({"action": "undo"})
        st3 = vedit({"action": "state"})
        ok("一次 undo 恢复旧路径与 missing 状态",
           undo_res.get("ok") is True and source_paths_map(st3) == pre_paths
           and sum(1 for s in st3.get("sources") or [] if s.get("missing") is True) == 5
           and source_row(st3, "matched.mp4").get("id") == matched_id, st3.get("sources"))
        undo_save = work / "undo.dtl"
        vedit({"action": "save", "path": str(undo_save)})
        undo_urls = project_clip_urls(undo_save) if undo_save.is_file() else {}
        ok("undo 后保存的工程 clips.sourceURL 回到旧路径",
           undo_urls.get("matched.mp4") == str(orig / "matched.mp4")
           and undo_urls.get("unique.mp4") == str(orig / "unique.mp4")
           and undo_urls.get("pick.mp4") == str(orig / "pick.mp4"),
           undo_urls)

        snap = call("GET", "/panel/snapshot?name=videorelink")
        ok("videorelink 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and pathlib.Path(snap.get("path", "")).exists()
           and os.path.getsize(snap.get("path", "")) > 1000, snap)
    finally:
        try:
            if editor_tab is not None:
                st = call("GET", "/state")
                for i in range(len(st.get("tabs") or []) - 1, -1, -1):
                    if (st["tabs"][i].get("url") or "").startswith("desire://tools/videoEditor"):
                        call("POST", "/close-tab", {"index": i})
                        break
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    print("video-project-relink OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
