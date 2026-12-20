#!/usr/bin/env python3
"""VideoPro 预览取消生命周期 E2E（v0.9.32 V-02）。

假工程（ffmpeg 生成短测试片）：预览票据/计数守恒；DEBUG 门闩把旧任务挂在
build/naturalSize 后，再发新编辑/新工程；释放旧任务后旧结果绝不覆盖最新预览，
丢弃原因/计数可核对；快速连续编辑/代理清理/新工程都只应用最新票据；
`videopreviewbusy` 离屏快照可拍。

前置：封闭实例（run-targeted 起）与 ffmpeg。不占前台。
用法：python3 tests/video-preview-lifecycle-e2e.py
"""
import json
import pathlib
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
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"))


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


def edit(body, timeout=90):
    return call("POST", "/video/edit", body, timeout=timeout)


def state():
    return edit({"action": "state"})


def lifecycle(st=None):
    return (st or state()).get("previewLifecycle") or {}


def clip_exposure(st, clip_id):
    for clip in st.get("clips") or []:
        if clip.get("id") == clip_id:
            color = clip.get("color")
            if isinstance(color, dict):
                return color.get("exposure")
    return None


def wait_until(predicate, timeout=15.0, interval=0.05):
    end = time.time() + timeout
    last = None
    while time.time() < end:
        last = state()
        if predicate(last):
            return last
        time.sleep(interval)
    return last


def open_editor():
    call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
    end = time.time() + 20
    while time.time() < end:
        st = state()
        if st.get("ok") is True:
            return st
        time.sleep(0.3)
    return {}


def hold(stage=None, release=False):
    body = {"release": release}
    if stage:
        body["stage"] = stage
    return call("POST", "/video/preview/hold", body)


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-preview-lifecycle-"))
    source = folder / "clip.mp4"
    try:
        made = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "color=c=blue:s=320x240:d=2:r=24",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000:duration=2",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "128k",
            "-shortest", str(source)], capture_output=True, text=True, timeout=120)
        ok("生成短测试片", source.is_file(), made.stderr[-240:])
        if not source.is_file():
            return 2

        initial = open_editor()
        ok("打开 VideoPro 编辑器", initial.get("ok") is True, initial)
        if initial.get("ok") is not True:
            return 1
        edit({"action": "new"})
        added = edit({"action": "addclip", "path": str(source), "track": "video"})
        ok("加入视频片段", added.get("ok") is True, added)
        st = wait_until(lambda s: s.get("ok") is True
                        and (s.get("previewLifecycle") or {}).get("busy") is False
                        and (s.get("previewLifecycle") or {}).get("applied", 0) >= 1)
        clips = [c for c in st.get("clips") or [] if c.get("kind") == "video"]
        clip_id = clips[0].get("id") if clips else None
        lc = lifecycle(st)
        ok("首个预览已应用且计数守恒",
           bool(clip_id) and lc.get("applied", 0) >= 1
           and lc.get("appliedTicket") == lc.get("latestTicket")
           and lc.get("busy") is False and lc.get("consistent") is True, (clip_id, lc))
        if not clip_id:
            return 1
        diag = call("GET", "/videopro/diag")
        diag_life = diag.get("previewLifecycle") or {}
        ok("诊断字段齐全（/videopro/diag 的 preview + previewLifecycle）",
           all(k in diag_life for k in ("issued", "applied", "discardedCancelled",
                                        "discardedSuperseded", "discardedStale", "discardedReleased",
                                        "pendingTicket", "appliedTicket", "latestTicket", "busy",
                                        "consistent"))
           and all(k in (diag.get("preview") or {}) for k in ("buildMs", "renderWidth", "sources"))
           and diag_life.get("consistent") is True,
           (diag_life, diag.get("preview")))

        # Scrub while a composition is in flight: applying it must not restore
        # the playhead captured when that build started.
        edit({"action": "play", "seek": 0.25})
        time.sleep(0.1)
        hold("build")
        edit({"action": "color", "op": "set", "id": clip_id, "exposure": 0.1})
        st_transport = wait_until(lambda s: lifecycle(s).get("held") is True, timeout=8)
        ok("跳转竞争的合成任务已挂起", lifecycle(st_transport).get("held") is True, st_transport)
        edit({"action": "play", "seek": 1.25})
        time.sleep(0.1)
        hold(release=True)
        wait_until(lambda s: lifecycle(s).get("busy") is False, timeout=15)
        time.sleep(0.2)
        transport = call("GET", "/videopro/diag").get("playback") or {}
        ok("合成替换保留构建期间最新跳转（实际播放器与播放头）",
           abs(transport.get("playerTime", -100) - 1.25) < .15
           and abs(transport.get("playhead", -100) - 1.25) < .15, transport)

        # 1) hold naturalSize → 旧任务挂起 → 新编辑取代 → 旧结果丢弃、最新应用
        hp = hold("naturalSize")
        ok("配置预览门闩 naturalSize", hp.get("ok") is True and hp.get("held") is True, hp)
        before = lifecycle()
        edit({"action": "color", "op": "set", "id": clip_id, "exposure": 0.25})
        st_held = wait_until(lambda s: lifecycle(s).get("held") is True, timeout=8)
        lc_held = lifecycle(st_held)
        ok("旧预览任务在 naturalSize 门闩处挂起",
           lc_held.get("held") is True and lc_held.get("busy") is True, lc_held)
        edit({"action": "color", "op": "set", "id": clip_id, "exposure": 0.6})
        st2 = wait_until(lambda s: lifecycle(s).get("busy") is False
                         and lifecycle(s).get("appliedTicket") == lifecycle(s).get("latestTicket")
                         and clip_exposure(s, clip_id) == 0.6, timeout=15)
        released = hold(release=True)
        time.sleep(0.35)
        st3 = state()
        lc3 = lifecycle(st3)
        discarded = (lc3.get("discardedCancelled", 0) + lc3.get("discardedSuperseded", 0))
        ok("释放旧任务后旧结果不覆盖最新预览",
           released.get("ok") is True
           and lc3.get("appliedTicket") == lc3.get("latestTicket")
           and clip_exposure(st3, clip_id) == 0.6
           and lc3.get("issued", 0) > before.get("issued", 0)
           and discarded > (before.get("discardedCancelled", 0)
                            + before.get("discardedSuperseded", 0)),
           (before, lc3))
        ok("最新预览应用后 busy=false 且计数守恒",
           lc3.get("busy") is False and lc3.get("consistent") is True
           and lc3.get("pendingTicket") is None and lc3.get("held") is False, lc3)

        # 2) hold build → 新编辑取代 → 同样丢弃旧任务
        hold("build")
        before2 = lifecycle()
        edit({"action": "color", "op": "set", "id": clip_id, "exposure": 0.2})
        st_b = wait_until(lambda s: lifecycle(s).get("held") is True, timeout=8)
        ok("旧预览任务在 build 门闩处挂起",
           lifecycle(st_b).get("held") is True, lifecycle(st_b))
        edit({"action": "color", "op": "set", "id": clip_id, "exposure": -0.4})
        wait_until(lambda s: lifecycle(s).get("busy") is False
                   and lifecycle(s).get("appliedTicket") == lifecycle(s).get("latestTicket")
                   and clip_exposure(s, clip_id) == -0.4, timeout=15)
        hold(release=True)
        time.sleep(0.3)
        st_c = state()
        lc_c = lifecycle(st_c)
        ok("build 门闩竞争：丢弃计数增加且最终为最新调色",
           clip_exposure(st_c, clip_id) == -0.4
           and lc_c.get("appliedTicket") == lc_c.get("latestTicket")
           and (lc_c.get("discardedCancelled", 0) + lc_c.get("discardedSuperseded", 0))
               > (before2.get("discardedCancelled", 0) + before2.get("discardedSuperseded", 0))
           and lc_c.get("consistent") is True, lc_c)

        # 3) 快速连续 25 次编辑：只应用最新票据，计数守恒
        before3 = lifecycle()
        last_exposure = None
        for i in range(25):
            last_exposure = round(-0.8 + i * 0.05, 3)
            r = edit({"action": "color", "op": "set", "id": clip_id,
                      "exposure": last_exposure})
            if r.get("ok") is not True:
                break
        st_fast = wait_until(lambda s: lifecycle(s).get("busy") is False
                             and lifecycle(s).get("appliedTicket") == lifecycle(s).get("latestTicket")
                             and clip_exposure(s, clip_id) == last_exposure, timeout=20)
        lc_fast = lifecycle(st_fast)
        ok("快速连续编辑后只应用最新票据",
           st_fast.get("ok") is True and clip_exposure(st_fast, clip_id) == last_exposure
           and lc_fast.get("appliedTicket") == lc_fast.get("latestTicket")
           and lc_fast.get("busy") is False and lc_fast.get("consistent") is True,
           (last_exposure, clip_exposure(st_fast, clip_id), lc_fast))
        ok("快速编辑产生取消/取代丢弃且计数增长",
           lc_fast.get("issued", 0) > before3.get("issued", 0)
           and (lc_fast.get("discardedCancelled", 0) + lc_fast.get("discardedSuperseded", 0))
               >= before3.get("discardedCancelled", 0) + before3.get("discardedSuperseded", 0) + 1
           and lc_fast.get("applied", 0) <= lc_fast.get("issued", 0),
           (before3, lc_fast))

        # 4) 代理清理触发重建：最终源仍是原片路径且最新票据应用
        before4 = lifecycle()
        proxy = edit({"action": "proxy", "op": "clear"})
        st_proxy = wait_until(lambda s: lifecycle(s).get("issued", 0) > before4.get("issued", 0)
                              and lifecycle(s).get("busy") is False
                              and lifecycle(s).get("appliedTicket") == lifecycle(s).get("latestTicket"),
                              timeout=15)
        lc_proxy = lifecycle(st_proxy)
        ok("代理清理触发重建并保持原片预览源",
           proxy.get("ok") is True and lc_proxy.get("consistent") is True
           and (st_proxy.get("previewSources") or []) == [str(source)]
           and lc_proxy.get("appliedTicket") == lc_proxy.get("latestTicket"),
           (proxy, st_proxy.get("previewSources"), lc_proxy))

        # 5) 挂起期间新建工程：旧任务丢弃，新工程预览/来源清空
        hold("naturalSize")
        edit({"action": "color", "op": "set", "id": clip_id, "exposure": 1.0})
        wait_until(lambda s: lifecycle(s).get("held") is True, timeout=8)
        created = edit({"action": "new"})
        st_new = wait_until(lambda s: lifecycle(s).get("busy") is False
                            and lifecycle(s).get("appliedTicket") == lifecycle(s).get("latestTicket")
                            and not (s.get("clips") or []), timeout=15)
        hold(release=True)
        time.sleep(0.3)
        st_after = state()
        lc_after = lifecycle(st_after)
        ok("挂起期间新建工程：旧任务不复活且新工程预览完成",
           created.get("ok") is True
           and not (st_after.get("clips") or [])
           and (st_after.get("previewSources") or []) == []
           and lc_after.get("consistent") is True and lc_after.get("busy") is False
           and lc_after.get("appliedTicket") == lc_after.get("latestTicket")
           and st_new.get("ok") is True, (created, lc_after))

        # 6) 徽标离屏快照可拍
        snap = call("GET", "/panel/snapshot?name=videopreviewbusy&width=320&height=96")
        snap_ok = bool(snap.get("path")) and pathlib.Path(snap.get("path", "")).is_file() \
            and pathlib.Path(snap.get("path", "")).stat().st_size > 100
        ok("videopreviewbusy 离屏快照可拍",
           snap_ok and snap.get("accessibilityIdentifier") == "video.preview.updating",
           snap)
    finally:
        try:
            hold(release=True)
        except Exception:
            pass
        shutil.rmtree(folder, ignore_errors=True)
    failed = [label for label, passed in checks if not passed]
    print(f"\nVideoPro 预览取消生命周期 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
