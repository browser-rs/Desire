#!/usr/bin/env python3
"""V-19 工程内自定义调色 Look E2E（v0.9.47）。

新建工程 + 两文字片段 → 调色 → colorlook save/list/apply/undo/rename/remove →
保存 .dtl 重开保留 → 错误码 → 快照 videocolorlook。不占前台/不联网。
"""
import json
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
          + ("" if cond or not detail else f" — {str(detail)[:500]}"), flush=True)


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


def vedit(body):
    return call("POST", "/video/edit", body)


def clips():
    st = call("POST", "/video/edit", {"action": "state"})
    return {c.get("id"): c for c in (st.get("clips") or [])}, st


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="video-colorlook-"))
    dtl = folder / "looks.dtl"
    from e2e_guard import instance_data_dir as _dd  # keep local
    automation = pathlib.Path(instance_data_dir()) / "Automation"
    automation.mkdir(parents=True, exist_ok=True)
    dtl = automation / f"video-look-{time.time_ns()}.dtl"
    try:
        opened = call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        end = time.time() + 25
        ready = False
        while time.time() < end:
            st0 = call("POST", "/video/edit", {"action": "state"})
            if st0.get("ok") is True:
                ready = True
                break
            time.sleep(0.3)
        ok("V-19 打开 VideoPro 编辑器", ready, opened)
        if not ready:
            return 1
        new = vedit({"action": "new"})
        ok("V-19 new project", new.get("ok") is True, new)
        a = vedit({"action": "addtext", "text": "A", "at": 0, "duration": 2})
        b = vedit({"action": "addtext", "text": "B", "at": 2, "duration": 2})
        ok("V-19 添加两个片段", a.get("ok") is True and b.get("ok") is True, [a, b])
        row, st = clips()
        ids = list(row.keys())
        ok("V-19 两片段可读", len(ids) >= 2, st.get("clips"))
        if len(ids) < 2:
            return 1
        clip_a, clip_b = ids[0], ids[1]
        # put B on another track? addtext may append to text track; both exist
        graded = vedit({"action": "color", "op": "set", "id": clip_a,
                        "exposure": 0.5, "warmth": 0.3, "preset": "warm"})
        ok("V-19 设置 clip A 调色", graded.get("ok") is True, graded)
        row, _ = clips()
        color_a = row.get(clip_a, {}).get("color") or {}
        ok("V-19 clip A colorGrade", abs(color_a.get("exposure", 0) - 0.5) < 1e-6, color_a)
        saved = vedit({"action": "colorlook", "op": "save", "name": "Warm Film", "clip": clip_a})
        look = saved.get("look") or {}
        look_id = look.get("id")
        ok("V-19 保存 Look", saved.get("ok") is True and bool(look_id)
           and (saved.get("looks") or [{}])[0].get("name") == "Warm Film", saved)
        dup = vedit({"action": "colorlook", "op": "save", "name": "warm film", "clip": clip_a})
        ok("V-19 重名拒绝", dup.get("error") == "duplicate-name", dup)
        neutral = vedit({"action": "colorlook", "op": "save", "name": "None", "clip": clip_b})
        ok("V-19 中性拒绝", neutral.get("error") == "neutral-grade", neutral)
        empty = vedit({"action": "colorlook", "op": "save", "name": "  ", "clip": clip_a})
        ok("V-19 空名拒绝", empty.get("error") == "invalid-name", empty)
        listed = vedit({"action": "colorlook", "op": "list"})
        ok("V-19 列表", listed.get("ok") is True and len(listed.get("looks") or []) == 1
           and listed["looks"][0].get("id") == look_id, listed)
        applied = vedit({"action": "colorlook", "op": "apply", "id": look_id, "clip": clip_b})
        ok("V-19 应用 Look", applied.get("ok") is True, applied)
        row, _ = clips()
        ca = row.get(clip_a, {}).get("color") or {}
        cb = row.get(clip_b, {}).get("color") or {}
        ok("V-19 apply 复制整份 grade", ca == cb and ca.get("lut", "") == cb.get("lut", "")
           and abs(cb.get("exposure", 0) - 0.5) < 1e-6, [ca, cb])
        undone = vedit({"action": "undo"})
        ok("V-19 一步 undo", undone.get("ok") is True, undone)
        row, _ = clips()
        ok("V-19 undo 恢复 B", row.get(clip_b, {}).get("color") in (None, {}), row.get(clip_b, {}).get("color"))
        renamed = vedit({"action": "colorlook", "op": "rename", "id": look_id,
                         "name": "Warm Film 2"})
        ok("V-19 重命名", renamed.get("ok") is True
           and any(l.get("name") == "Warm Film 2" for l in renamed.get("looks") or []), renamed)
        # save .dtl then reload
        saved_dtl = vedit({"action": "save", "path": str(dtl)})
        ok("V-19 保存 .dtl", saved_dtl.get("ok") is True and dtl.is_file(), saved_dtl)
        vedit({"action": "new"})
        loaded = vedit({"action": "load", "path": str(dtl)})
        ok("V-19 重新载入 .dtl", loaded.get("ok") is True, loaded)
        listed = vedit({"action": "colorlook", "op": "list"})
        ok("V-19 重开后 Look 保留", listed.get("ok") is True
           and any(l.get("id") == look_id and l.get("name") == "Warm Film 2"
                   for l in listed.get("looks") or []), listed)
        bad_apply = vedit({"action": "colorlook", "op": "apply", "id": "00000000-0000-0000-0000-000000000000",
                           "clip": clip_b})
        ok("V-19 不存在 look-not-found", bad_apply.get("error") == "look-not-found", bad_apply)
        removed = vedit({"action": "colorlook", "op": "remove", "id": look_id})
        ok("V-19 删除 Look", removed.get("ok") is True and len(removed.get("looks") or []) == 0, removed)
        row, _ = clips()
        b_color = row.get(clip_b, {}).get("color")
        ok("V-19 删除不改 clip", (b_color or {}).get("exposure") == 0.5
           or b_color in (None, {}), b_color)
        snap = call("GET", "/panel/snapshot?name=videocolorlook", timeout=60)
        ok("V-19 videocolorlook 快照", snap.get("path")
           and pathlib.Path(snap.get("path", "")).is_file()
           and snap.get("width", 0) >= 480 and snap.get("height", 0) >= 500, snap)
        passed = sum(1 for _, cond in checks if cond)
        print(f"\nvideo-color-look E2E: {passed}/{len(checks)} passed")
        return 0 if passed == len(checks) else 1
    finally:
        vedit({"action": "new"})
        try:
            dtl.unlink(missing_ok=True)
        except Exception:
            pass
        shutil.rmtree(folder, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
