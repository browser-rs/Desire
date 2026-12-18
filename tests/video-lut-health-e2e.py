#!/usr/bin/env python3
"""VideoPro 工程 LUT 体检与缺失重链 E2E（v0.9.40 V-12）。

覆盖：工程 LUT 健康分类 ok/missing；选目录按逻辑名（去 hash8 前缀）匹配/多候选/缺失/无效；
preview 只读；apply 全量校验（候选缺失/无效/健康拒绝/冲突）、一次更新保留 intensity/其余调色、
一步 undo；clear 确认/健康拒绝/仅清引用；源 LUT 不变；快照。
前置：封闭实例 + ffmpeg；不占前台、不联网。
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
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def make_video(path: pathlib.Path, color: str):
    made = subprocess.run([
        FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
        "-f", "lavfi", "-i", f"color=c={color}:s=64x36:d=1:r=12",
        "-c:v", "libx264", "-pix_fmt", "yuv420p", "-g", "12", str(path),
    ], capture_output=True, text=True, timeout=120)
    return made.returncode == 0 and path.is_file(), made.stderr[-300:]


def write_cube(path: pathlib.Path, title: str, shift: int = 0):
    path.parent.mkdir(parents=True, exist_ok=True)
    rows = [
        "LUT_3D_SIZE 2",
        f"TITLE \"{title}\"",
    ]
    for b in (0, 1):
        for g in (0, 1):
            for r in (0, 1):
                rr = min(1.0, r + (shift % 2) * 0.05)
                gg = g
                bb = b
                rows.append(f"{rr:.3f} {gg:.3f} {bb:.3f}")
    path.write_text("\n".join(rows) + "\n", encoding="utf-8")


def clip_by_id(state, cid):
    return next((c for c in (state.get("clips") or []) if c.get("id") == cid), {})


def color_of(clip):
    value = clip.get("color")
    return value if isinstance(value, dict) else {}


def health():
    return call("GET", "/video/project/luts/health")


def wait_until(fn, timeout=25):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        try:
            last = fn()
            if last:
                return last
        except Exception:
            pass
        time.sleep(0.25)
    return last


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
    data_dir = pathlib.Path(instance_data_dir())
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-v12-lut-", dir=data_dir))
    videos = work / "videos"
    luts = work / "luts"
    backup = work / "backup"
    try:
        ok("四项封闭门", startup.get("dataDir") and startup.get("prefs") == "isolated"
           and startup.get("secrets") == "file" and startup.get("windowFrames") == "blocked")
        made = []
        for name, color in [("v1.mp4", "red"), ("v2.mp4", "green"), ("v3.mp4", "blue")]:
            videos.mkdir(parents=True, exist_ok=True)
            good, detail = make_video(videos / name, color)
            made.append(good)
            if not good:
                print("ffmpeg failed:", detail)
        ok("生成 3 条小视频夹具", all(made))
        if not all(made):
            return 1
        lut1 = luts / "look1.cube"
        lut2 = luts / "look2.cube"
        write_cube(lut1, "look1")
        write_cube(lut2, "look2")
        lut1_sha, lut2_sha = sha(lut1), sha(lut2)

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
        for name in ("v1.mp4", "v2.mp4", "v3.mp4"):
            vedit({"action": "addclip", "path": str(videos / name)})
        st = wait_until(lambda: (lambda s: s if len(s.get("clips") or []) == 3 else None)(
            vedit({"action": "state"})))
        ok("加入 3 条视频片段", bool(st), st)
        if not st:
            return 1
        clips = st.get("clips") or []
        by_label = {c.get("label"): c for c in clips}
        c1 = by_label.get("v1.mp4", {}).get("id")
        c2 = by_label.get("v2.mp4", {}).get("id")
        c3 = by_label.get("v3.mp4", {}).get("id")
        ok("解析 3 个片段 id", bool(c1 and c2 and c3), (c1, c2, c3))
        if not (c1 and c2 and c3):
            return 1

        # 给 clip1/clip2 同一 LUT，clip3 健康 LUT。
        for cid in (c1, c2):
            got = vedit({"action": "color", "op": "lut", "id": cid, "path": str(lut1)})
            ok(f"片段套用 LUT look1（{cid[:8]}）", got.get("ok") is True, got)
        assign3 = vedit({"action": "color", "op": "lut", "id": c3, "path": str(lut2)})
        ok("片段3套用 LUT look2", assign3.get("ok") is True, assign3)
        set_exp = vedit({"action": "color", "op": "set", "id": c1,
                         "exposure": 0.4, "lutIntensity": 0.6})
        ok("片段1设置 exposure=0.4 / lutIntensity=0.6",
           set_exp.get("ok") is True, set_exp)
        st = vedit({"action": "state"})
        a1, a2, a3 = clip_by_id(st, c1), clip_by_id(st, c2), clip_by_id(st, c3)
        managed1 = color_of(a1).get("lut")
        managed2 = color_of(a3).get("lut")
        ok("clip1/clip2 共享受管 LUT，clip3 独立受管 LUT",
           bool(managed1) and color_of(a2).get("lut") == managed1
           and bool(managed2) and managed2 != managed1, (managed1, managed2))
        ok("初始片段1调色值保存",
           abs((color_of(a1).get("exposure") or 0) - 0.4) < 1e-6
           and abs((color_of(a1).get("lutIntensity") or 0) - 0.6) < 1e-6,
           color_of(a1))
        if not managed1 or not managed2:
            return 1
        h = health()
        entries = {e.get("pathKey"): e for e in (h.get("entries") or [])}
        e1 = entries.get(managed1, {})
        ok("健康检查显示 2 条 ok LUT",
           h.get("ok") is True and h.get("summary", {}).get("total") == 2
           and h.get("summary", {}).get("ok") == 2
           and e1.get("status") == "ok" and e1.get("clipCount") == 2
           and e1.get("title") == "look1" and e1.get("dimension") == 2, h)
        ok("受管 LUT 文件存在", os.path.isfile(managed1) and os.path.isfile(managed2))

        # 模拟受管 LUT 丢失。
        os.remove(managed1)
        h = health()
        entries = {e.get("pathKey"): e for e in (h.get("entries") or [])}
        e1 = entries.get(managed1, {})
        ok("删除受管文件后健康检查标 missing/affectedClips=2",
           h.get("summary", {}).get("missing") == 1
           and h.get("summary", {}).get("affectedClips") == 2
           and e1.get("status") == "missing"
           and e1.get("errorCode") == "missing-file", h)

        # 候选目录：replacement/sub/look1.cube（不同内容，同逻辑名）→ matched；ambiguous → 2；无效目录。
        repl = backup / "replacement" / "sub" / "look1.cube"
        write_cube(repl, "look1-replacement", shift=1)
        write_cube(backup / "ambiguous" / "a" / "look1.cube", "amb-a")
        write_cube(backup / "ambiguous" / "b" / "look1.cube", "amb-b")
        bad_lut = backup / "bad" / "look1.cube"
        bad_lut.parent.mkdir(parents=True, exist_ok=True)
        bad_lut.write_text("not a cube\n", encoding="utf-8")
        repl_sha = sha(repl)

        pv = call("POST", "/video/project/luts/relink/preview", {
            "folder": str(backup / "replacement")})
        items = {i.get("pathKey"): i for i in (pv.get("items") or [])}
        item = items.get(managed1, {})
        ok("预览按去哈希前缀匹配 replacement（matched/title）",
           pv.get("ok") is True and item.get("state") == "matched"
           and (item.get("candidate") or {}).get("path") == str(repl)
           and (item.get("candidate") or {}).get("title") == "look1-replacement",
           pv)
        pv_amb = call("POST", "/video/project/luts/relink/preview", {
            "folder": str(backup / "ambiguous")})
        item_amb = next((i for i in (pv_amb.get("items") or [])
                         if i.get("pathKey") == managed1), {})
        ok("预览多候选 → ambiguous（2 候选）",
           item_amb.get("state") == "ambiguous"
           and len(item_amb.get("candidates") or []) == 2, item_amb)
        pv_bad = call("POST", "/video/project/luts/relink/preview", {
            "folder": str(backup / "bad")})
        item_bad = next((i for i in (pv_bad.get("items") or [])
                         if i.get("pathKey") == managed1), {})
        ok("预览坏候选 → invalid/candidate-invalid",
           item_bad.get("state") == "invalid"
           and item_bad.get("reason") == "candidate-invalid", item_bad)
        bad_folder = call("POST", "/video/project/luts/relink/preview", {
            "folder": str(work / "no-such-dir")})
        ok("预览文件夹错误 → folder-not-found",
           bad_folder.get("code") == "folder-not-found", bad_folder)
        ok("预览只读：片段 LUT 引用未变且源文件哈希不变",
           color_of(clip_by_id(vedit({"action": "state"}), c1)).get("lut") == managed1
           and sha(repl) == repl_sha and sha(lut1) == lut1_sha)

        # apply 错误路径
        no_confirm = call("POST", "/video/project/luts/clear", {
            "paths": [managed1]})
        ok("clear 缺 confirm → confirm-required",
           no_confirm.get("code") == "confirm-required", no_confirm)
        healthy_clear = call("POST", "/video/project/luts/clear", {
            "paths": [managed2], "confirm": True})
        ok("clear 健康引用 → lut-ok 且 clip3 仍引用",
           healthy_clear.get("code") == "lut-ok"
           and color_of(clip_by_id(vedit({"action": "state"}), c3)).get("lut") == managed2,
           healthy_clear)
        unknown_clear = call("POST", "/video/project/luts/clear", {
            "paths": ["/no/such/ref.cube"], "confirm": True})
        ok("clear 未引用路径 → lut-not-found",
           unknown_clear.get("code") == "lut-not-found", unknown_clear)
        missing_candidate = call("POST", "/video/project/luts/relink/apply", {
            "mappings": [{"fromPath": managed1, "newPath": str(work / "nope.cube")}]})
        ok("apply 候选缺失 → candidate-missing 且不改片段",
           missing_candidate.get("code") == "candidate-missing"
           and color_of(clip_by_id(vedit({"action": "state"}), c1)).get("lut") == managed1,
           missing_candidate)
        invalid_candidate = call("POST", "/video/project/luts/relink/apply", {
            "mappings": [{"fromPath": managed1, "newPath": str(bad_lut)}]})
        ok("apply 候选无效 → candidate-invalid 且不改片段",
           invalid_candidate.get("code") == "candidate-invalid"
           and color_of(clip_by_id(vedit({"action": "state"}), c1)).get("lut") == managed1,
           invalid_candidate)
        healthy_apply = call("POST", "/video/project/luts/relink/apply", {
            "mappings": [{"fromPath": managed2, "newPath": str(repl)}]})
        ok("apply 健康引用 → lut-ok",
           healthy_apply.get("code") == "lut-ok", healthy_apply)
        dup_apply = call("POST", "/video/project/luts/relink/apply", {
            "mappings": [
                {"fromPath": managed1, "newPath": str(repl)},
                {"fromPath": managed1, "newPath": str(repl)},
            ]})
        ok("apply 重复 fromPath → mapping-conflict",
           dup_apply.get("code") == "mapping-conflict", dup_apply)

        # 合法 apply：保留 intensity/其他调色；一次更新两个片段。
        applied = call("POST", "/video/project/luts/relink/apply", {
            "mappings": [{"fromPath": managed1, "newPath": str(repl)}]})
        ok("apply 成功并返回 updatedClips=2",
           applied.get("ok") is True and applied.get("updatedClips") == 2
           and len(applied.get("applied") or []) == 1, applied)
        new_managed = ((applied.get("applied") or [{}])[0]).get("newPath")
        st = vedit({"action": "state"})
        a1, a2, a3 = clip_by_id(st, c1), clip_by_id(st, c2), clip_by_id(st, c3)
        ok("clip1/clip2 引用更新为新受管路径且 clip3 不变",
           bool(new_managed) and color_of(a1).get("lut") == new_managed
           and color_of(a2).get("lut") == new_managed
           and color_of(a3).get("lut") == managed2, (new_managed, managed2))
        ok("apply 保留 exposure 与 lutIntensity 及新 LUT 文件存在",
           abs((color_of(a1).get("exposure") or 0) - 0.4) < 1e-6
           and abs((color_of(a1).get("lutIntensity") or 0) - 0.6) < 1e-6
           and os.path.isfile(new_managed or ""), color_of(a1))
        ok("apply 不改源 LUT 文件", sha(repl) == repl_sha and sha(lut1) == lut1_sha)

        # 一步 undo 回退重链引用
        undone = vedit({"action": "undo"})
        ok("undo 可调用", undone.get("ok") is True, undone)
        st = vedit({"action": "state"})
        u1 = clip_by_id(st, c1)
        u2 = clip_by_id(st, c2)
        ok("一次 undo 回退 clip1/clip2 到旧引用并保留调色",
           color_of(u1).get("lut") == managed1
           and color_of(u2).get("lut") == managed1
           and abs((color_of(u1).get("exposure") or 0) - 0.4) < 1e-6, color_of(u1))

        # 清除缺失引用
        cleared = call("POST", "/video/project/luts/clear", {
            "paths": [managed1], "confirm": True})
        ok("clear 缺失引用成功 updatedClips=2",
           cleared.get("ok") is True and cleared.get("updatedClips") == 2, cleared)
        st = vedit({"action": "state"})
        c1_after, c2_after, c3_after = (clip_by_id(st, c1), clip_by_id(st, c2),
                                        clip_by_id(st, c3))
        ok("clear 只清 lutPath 并保留 exposure；clip3 不受影响",
           (color_of(c1_after).get("lut") or "") == ""
           and (color_of(c2_after).get("lut") or "") == ""
           and abs((color_of(c1_after).get("exposure") or 0) - 0.4) < 1e-6
           and color_of(c3_after).get("lut") == managed2,
           (color_of(c1_after), color_of(c2_after), color_of(c3_after),
            managed1, managed2))
        h_after = health()
        ok("clear 后健康检查只剩 clip3 的健康 LUT",
           h_after.get("summary", {}).get("total") == 1
           and h_after.get("summary", {}).get("ok") == 1
           and h_after.get("summary", {}).get("missing") == 0, h_after)

        snap = call("GET", "/panel/snapshot?name=videoluthealth")
        ok("videoluthealth 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100, snap)
    finally:
        try:
            shutil.rmtree(work, ignore_errors=True)
        except Exception:
            pass

    failed = [label for label, good in checks if not good]
    print(f"\nVideoPro LUT 体检 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
