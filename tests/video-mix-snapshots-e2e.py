#!/usr/bin/env python3
r"""VideoPro 轨道混音快照 E2E（v0.9.30 ⑤-1）。

项目内保存/更新/重命名/删除/应用混音方案：只捕获 audio/video 轨（忽略 text）、
同名不自动覆盖、应用匹配 track UUID、缺失轨计数、新轨保持、false/0 归 nil、
无变化不新增 undo、一次 undo 回退并保留方案、导出频段验证可闻轨、工程保存/
重开与未知版本/坏增益条目 opaque 原位保留、旧工程缺 mixSnapshots 兼容、
videomixsnapshots 离屏快照。

前置：封闭实例（run-targeted 起）与 ffmpeg。不占前台。
用法：python3 tests/video-mix-snapshots-e2e.py（bash tests/run-targeted.sh video-mix-snapshots）
"""
import json
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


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


def video_edit(body, timeout=180):
    return call("POST", "/video/edit", body, timeout=timeout)


def track_state():
    return video_edit({"action": "state"})


def track_by_id(state, tid):
    return next((t for t in state.get("tracks") or [] if t.get("id") == tid), None)


def add_audio_track(name):
    r = video_edit({"action": "track", "op": "add", "kind": "audio", "name": name})
    return r.get("id") if r.get("ok") is True else None


def track_op(op, tid, **extra):
    return video_edit({"action": "track", "op": op, "id": tid, **extra})


def add_clip(path, track_id):
    return video_edit({"action": "addclip", "path": str(path), "track": "audio",
                       "trackID": track_id, "duration": 2})


def set_mute(tid, want):
    cur = track_by_id(track_state(), tid)
    if cur and bool(cur.get("muted")) != want:
        track_op("mute", tid)


def set_solo(tid, want):
    cur = track_by_id(track_state(), tid)
    if cur and bool(cur.get("solo")) != want:
        track_op("solo", tid)


def set_gain(tid, gain):
    return track_op("gain", tid, gainDB=gain)


def mixsnapshot(op, **extra):
    return video_edit({"action": "mixsnapshot", "op": op, **extra})


def snapshots():
    r = mixsnapshot("list")
    return r.get("snapshots") or [], r.get("ignoredCount")


def export_audio(path):
    return video_edit({"action": "export", "path": str(path), "preset": {"codec": "audio"}})


def band_mean(path, freq):
    run = subprocess.run([
        FFMPEG, "-hide_banner", "-nostats", "-i", str(path),
        "-af", f"bandpass=f={freq}:width_type=h:w=45,volumedetect",
        "-f", "null", "-"], capture_output=True, text=True, timeout=120)
    m = re.search(r"mean_volume: ([-\d.]+) dB", run.stderr)
    return float(m.group(1)) if m else None


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-mix-snap-"))
    tone440 = folder / "tone440.m4a"
    tone880 = folder / "tone880.m4a"
    project_path = folder / "mix-snap.dtl"
    tab_index = None
    try:
        made = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000:duration=2",
            "-c:a", "aac", "-b:a", "128k", str(tone440)], capture_output=True, text=True, timeout=120)
        made2 = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "sine=frequency=880:sample_rate=48000:duration=2",
            "-c:a", "aac", "-b:a", "128k", str(tone880)], capture_output=True, text=True, timeout=120)
        ok("生成双音夹具", tone440.is_file() and tone880.is_file(),
           (made.stderr + made2.stderr)[-200:])
        if not (tone440.is_file() and tone880.is_file()):
            return 2

        call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        deadline = time.time() + 20
        ready = False
        while time.time() < deadline:
            state = video_edit({"action": "state"})
            if isinstance(state, dict) and "error" not in state:
                ready = True
                break
            time.sleep(0.3)
        ok("打开 VideoPro 会话", ready, str(state)[:200])
        if not ready:
            return 1
        tabs = call("GET", "/state").get("tabs") or []
        for idx, tab in enumerate(tabs):
            if tab.get("selected") and "videoEditor" in (tab.get("url") or ""):
                tab_index = idx
                break

        video_edit({"action": "new"})
        a = add_audio_track("Voice")
        b = add_audio_track("Music")
        ok("新建工程并添加 Voice/Music 音频轨",
           bool(a and b and a != b) and add_clip(tone440, a).get("ok") is True
           and add_clip(tone880, b).get("ok") is True, (a, b))
        control = folder / "control.m4a"
        export_audio(control)
        c440, c880 = band_mean(control, 440), band_mean(control, 880)
        ok("对照导出双频段可测量", c440 is not None and c880 is not None
           and c440 > -45 and c880 > -45, (c440, c880))

        # 方案 A：Voice solo + -6 dB；Music muted。
        set_mute(a, False)
        set_solo(a, True)
        set_gain(a, -6)
        set_mute(b, True)
        set_solo(b, False)
        saved_a = mixsnapshot("save", name="Voice Lead")
        snap_a = saved_a.get("snapshot") or {}
        snap_a_id = snap_a.get("id") or ""
        ok("保存方案 Voice Lead：只含 audio/video 轨（忽略 text）并回显设置",
           saved_a.get("ok") is True and bool(snap_a_id)
           and snap_a.get("schemaVersion") == 1
           and snap_a.get("name") == "Voice Lead"
           and bool(snap_a.get("createdAt"))
           and {t.get("trackID") for t in snap_a.get("tracks") or []}
               >= {a, b}
           and all(t.get("trackID") != next(
               (tr["id"] for tr in track_state().get("tracks") or []
                if tr.get("kind") == "text"), "") for t in snap_a.get("tracks") or [])
           and next(t for t in snap_a.get("tracks") or [] if t.get("trackID") == a)
               == {"trackID": a, "muted": False, "solo": True, "gainDB": -6}
           and next(t for t in snap_a.get("tracks") or [] if t.get("trackID") == b)
               == {"trackID": b, "muted": True, "solo": False, "gainDB": 0},
           saved_a)
        listed, ignored = snapshots()
        ok("list 返回方案与 ignoredCount=0",
           len(listed) == 1 and listed[0].get("id") == snap_a_id and ignored == 0, listed)

        dup = mixsnapshot("save", name="Voice Lead")
        bad_empty = mixsnapshot("save", name="   ")
        bad_long = mixsnapshot("save", name="x" * 61)
        ok("同名不自动覆盖；空/超长名字拒绝",
           dup.get("ok") is not True and "duplicate-name" in str(dup.get("error"))
           and bad_empty.get("ok") is not True and "name-required" in str(bad_empty.get("error"))
           and bad_long.get("ok") is not True and "name-too-long" in str(bad_long.get("error"))
           and len(snapshots()[0]) == 1, (dup, bad_empty, bad_long))

        # 改成 Music solo，保存方案 B。
        set_solo(a, False)
        set_gain(a, 0)
        set_mute(a, True)
        set_mute(b, False)
        set_solo(b, True)
        saved_b = mixsnapshot("save", name="Music Focus")
        snap_b_id = (saved_b.get("snapshot") or {}).get("id") or ""
        ok("保存第二个方案 Music Focus",
           saved_b.get("ok") is True and bool(snap_b_id)
           and saved_b.get("count") == 2, saved_b)

        # 应用方案 A：一步 undo + 导出可闻性 + 保留方案。
        applied = mixsnapshot("apply", id=snap_a_id)
        st = track_state()
        ta, tb = track_by_id(st, a), track_by_id(st, b)
        ok("应用 Voice Lead：Voice solo/-6 恢复，Music muted；receipt 字段完整",
           applied.get("ok") is True
           and set(applied.get("appliedTrackIDs") or []) == {a, b}
           and applied.get("missingTrackIDs") == []
           and applied.get("unchangedCount", -1) >= 2
           and applied.get("applied") == len(applied.get("appliedTrackIDs") or [])
           and ta.get("solo") is True and ta.get("muted") is False
           and abs(ta.get("gainDB", 0) + 6) < 0.001
           and tb.get("muted") is True and tb.get("solo") is False
           and ta.get("audible") is True and tb.get("audible") is False,
           (applied, ta, tb))
        applied_file = folder / "applied-voice.m4a"
        export_audio(applied_file)
        av440, av880 = band_mean(applied_file, 440), band_mean(applied_file, 880)
        ok("应用后导出仅 Voice 可闻（440Hz 约 -6dB，880Hz 消失）",
           av440 is not None and av880 is not None
           and abs((av440 - c440) + 6) <= 2.5 and av880 <= c880 - 12,
           (av440, av880, c440, c880))

        noop = mixsnapshot("apply", id=snap_a_id)
        ok("无变化应用不新增 undo（appliedTrackIDs 空）",
           noop.get("ok") is True and noop.get("appliedTrackIDs") == []
           and noop.get("unchangedCount", 0) >= 3, noop)

        # 一次 undo 回到 Music Focus 状态，方案仍在。
        video_edit({"action": "undo"})
        st = track_state()
        ta, tb = track_by_id(st, a), track_by_id(st, b)
        ok("应用是一步 undo，撤销后回到旧混音且方案不丢",
           ta.get("muted") is True and ta.get("solo") is False
           and abs(ta.get("gainDB", 0)) < 0.001
           and tb.get("solo") is True and tb.get("muted") is False
           and len(snapshots()[0]) == 2, (ta, tb, snapshots()[0]))

        # 重命名/同名校验/删除。
        renamed = mixsnapshot("rename", id=snap_a_id, name="Voice Lead 2")
        dup_rename = mixsnapshot("rename", id=snap_a_id, name="Music Focus")
        ok("重命名生效；重命名为已有名字被拒",
           renamed.get("ok") is True
           and (renamed.get("snapshot") or {}).get("name") == "Voice Lead 2"
           and dup_rename.get("ok") is not True
           and "duplicate-name" in str(dup_rename.get("error")), (renamed, dup_rename))
        removed = mixsnapshot("remove", id=snap_b_id)
        missing_apply = mixsnapshot("apply", id=snap_b_id)
        ok("删除方案后列表减少且应用未知 id 被拒",
           removed.get("ok") is True and removed.get("count") == 1
           and len(snapshots()[0]) == 1
           and missing_apply.get("ok") is not True
           and "snapshot-not-found" in str(missing_apply.get("error")),
           (removed, missing_apply))

        # 用 replacingID 显式更新已有方案名/轨道，保留 id。
        set_mute(a, False)
        set_solo(a, True)
        set_gain(a, -3)
        set_mute(b, True)
        set_solo(b, False)
        before_a = next(s for s in snapshots()[0] if s.get("id") == snap_a_id)
        updated = mixsnapshot("save", id=snap_a_id, name="Voice Lead 2")
        updated_snap = updated.get("snapshot") or {}
        ok("显式 id 更新方案：保留 id/createdAt、刷新轨道设置、数量不变",
           updated.get("ok") is True and updated_snap.get("id") == snap_a_id
           and updated_snap.get("createdAt") == before_a.get("createdAt")
           and next(t for t in updated_snap.get("tracks") or [] if t.get("trackID") == a)
               .get("gainDB") == -3
           and updated.get("count") == 1, updated)

        # 删除 Voice 轨（缺失轨）+ 新建 C 轨（保持当前设置）+ 缺失 solo 不压静音。
        track_op("remove", a)
        c = add_audio_track("New Track")
        set_gain(c, 3)
        set_solo(c, False)
        set_mute(c, False)
        applied_missing = mixsnapshot("apply", id=snap_a_id)
        st = track_state()
        tc = track_by_id(st, c)
        tb = track_by_id(st, b)
        ok("应用缺失轨道方案：missingTrackIDs 计数、不新建旧轨、新轨保持当前设置且不被幽灵 solo 压静音",
           applied_missing.get("ok") is True
           and a in (applied_missing.get("missingTrackIDs") or [])
           and track_by_id(st, a) is None
           and tc is not None and abs(tc.get("gainDB", 0) - 3) < 0.001
           and tc.get("audible") is True and tb.get("muted") is True,
           (applied_missing, tc, tb))

        # 工程保存/重开保留方案；手改文件注入未知版本/坏增益项 -> opaque 保留并计数。
        video_edit({"action": "save", "path": str(project_path)})
        saved_raw = project_path.read_text(encoding="utf-8") if project_path.is_file() else ""
        saved_json = json.loads(saved_raw) if saved_raw else {}
        ok("保存工程文件含 mixSnapshots（无音频路径/片段复制）",
           saved_json.get("mixSnapshots") is not None
           and len(saved_json.get("mixSnapshots") or []) == 1
           and "tone440" not in json.dumps(saved_json.get("mixSnapshots")), saved_raw[:400])
        video_edit({"action": "new"})
        loaded = video_edit({"action": "load", "path": str(project_path)})
        loaded_list, loaded_ignored = snapshots()
        ok("工程重开恢复方案与轨道混音",
           loaded.get("ok") is True and len(loaded_list) == 1
           and loaded_list[0].get("id") == snap_a_id and loaded_ignored == 0,
           (loaded, loaded_list))

        # 注入 unknown schemaVersion 2 + bad gain 快照并重开。
        saved_json["mixSnapshots"] = [
            saved_json["mixSnapshots"][0],
            {"schemaVersion": 2, "id": "future-snapshot", "name": "Future"},
            {"schemaVersion": 1, "id": "bad-snapshot", "name": "Bad",
             "createdAt": 0,
             "tracks": [{"trackID": a, "muted": False, "solo": False, "gainDB": 99}]},
        ]
        project_path.write_text(json.dumps(saved_json), encoding="utf-8")
        video_edit({"action": "new"})
        video_edit({"action": "load", "path": str(project_path)})
        mixed_list, mixed_ignored = snapshots()
        ok("未知版本/坏增益条目按项隔离为 opaque 并显示 ignoredCount",
           len(mixed_list) == 1 and mixed_list[0].get("id") == snap_a_id
           and mixed_ignored == 2, (mixed_list, mixed_ignored))
        video_edit({"action": "save", "path": str(project_path)})
        rewritten = project_path.read_text(encoding="utf-8") if project_path.is_file() else ""
        try:
            rewrites = json.loads(rewritten).get("mixSnapshots") or []
        except Exception:
            rewrites = []
        future_kept = next((x for x in rewrites if x.get("id") == "future-snapshot"), {})
        bad_kept = next((x for x in rewrites if x.get("id") == "bad-snapshot"), {})
        ok("未知/坏 opaque 条目在重新保存时原位保留",
           future_kept.get("schemaVersion") == 2 and future_kept.get("name") == "Future"
           and bad_kept.get("schemaVersion") == 1
           and (bad_kept.get("tracks") or [{}])[0].get("gainDB") == 99,
           rewrites)

        # 旧工程缺 mixSnapshots 兼容。
        saved_json.pop("mixSnapshots", None)
        project_path.write_text(json.dumps(saved_json), encoding="utf-8")
        video_edit({"action": "new"})
        video_edit({"action": "load", "path": str(project_path)})
        old_list, old_ignored = snapshots()
        ok("旧工程缺 mixSnapshots 正常加载为空方案",
           len(old_list) == 0 and old_ignored == 0, (old_list, old_ignored))

        shot = call("GET", "/panel/snapshot?name=videomixsnapshots", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("videomixsnapshots 离屏快照拍得出来且含方案/忽略计数",
           shot_path.is_file() and shot_path.stat().st_size > 1500
           and shot.get("snapshots") == 2 and shot.get("ignoredCount") == 1, shot)
    finally:
        try:
            if tab_index is not None:
                call("POST", "/close-tab", {"index": tab_index})
        except Exception:
            pass
        shutil.rmtree(folder, ignore_errors=True)
    failed = [label for label, good in checks if not good]
    print(f"\nVideoPro 混音快照 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
