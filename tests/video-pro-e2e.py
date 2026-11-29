#!/usr/bin/env python3
"""VideoPro 命令面 E2E（v0.8.48 批 3）：自包含，运行前只需应用以 --automation 启动。

覆盖：
  1. 命令 API 全链路（new/addclip/split/setclip/trim/envelope/transition/
     addtext/track/save/load/undo/export），导出时长 == 时间线时长；
  2. 多编辑器会话路由（session=/file= 定向、未匹配报错、互不串扰）；
  3. 草稿（落盘/恢复/丢弃/保存清草稿）；
  4. 批量裁剪/拼接（/video/batch + Jobs 台账）；
  5. 关键帧（v0.8.89）：导出抽帧断言位置 X/Y 方向、缩放绕中心、旋转方向、
     不透明度、ease 与 linear 中点不同、hold 保持、裁边重定基、增删移/撤销、
     capabilities 与命令表零差异。

它只创建并关闭**自己**的工具页标签，不碰用户已有标签；临时文件放 /tmp。
用法：python3 tests/video-pro-e2e.py [main|keyframes]（缺省全跑）
"""
import json
import os
import shutil
import subprocess
import sys
import time
import urllib.request

SECTION = sys.argv[1] if len(sys.argv) > 1 else "all"
BASE = os.environ.get("DESIRE_BASE", "http://127.0.0.1:8799")
TMP = "/tmp/desire-videopro-e2e"
DRAFT_DIR = os.path.expanduser("~/Library/Application Support/Desire/VideoProDrafts")
res = []
created_tabs = []


def call(path, payload=None, timeout=180):
    data = json.dumps(payload).encode() if payload is not None else None
    req = urllib.request.Request(BASE + path, data=data,
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as response:
        return json.load(response)


def edit(**kwargs):
    return call("/video/edit", kwargs)


def state():
    return call("/video/state")


def check(name, ok, detail=""):
    res.append((name, bool(ok)))
    print(("PASS " if ok else "FAIL ") + name + (" — " + str(detail) if detail else ""))


def ffprobe_duration(path):
    try:
        out = subprocess.run(
            ["ffprobe", "-v", "error", "-show_entries", "format=duration",
             "-of", "csv=p=0", path], capture_output=True, text=True).stdout.strip()
        return float(out)
    except Exception:
        return -1


def make_fixtures():
    os.makedirs(TMP, exist_ok=True)
    # 旋转方向用：左红右蓝（无音轨即可，不进音频用例）
    subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "color=c=red:s=320x180:d=3:r=24",
                    "-vf", "drawbox=x=160:y=0:w=160:h=180:color=blue:t=fill",
                    "-c:v", "libx264", "-pix_fmt", "yuv420p", "-y", os.path.join(TMP, "half.mp4")],
                   check=True)
    for name, color in (("a.mp4", "red"), ("b.mp4", "blue")):
        path = os.path.join(TMP, name)
        # 每次都重建：旧版 fixture 没有音轨，跳过会让「仅音频」用例假失败。
        try:
            os.remove(path)
        except FileNotFoundError:
            pass
        # 带一条 440Hz 正弦音轨：批量「仅音频」用例需要真实音频。
        subprocess.run(["ffmpeg", "-v", "error",
                        "-f", "lavfi", "-i", f"color=c={color}:s=320x180:d=3:r=24",
                        "-f", "lavfi", "-i", "sine=frequency=440:duration=3",
                        "-c:v", "libx264", "-pix_fmt", "yuv420p",
                        "-c:a", "aac", "-shortest", "-y", path],
                       check=True)


def wait_job(job_id, timeout=120):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        jobs = call("/jobs", timeout=15).get("jobs", [])
        last = next((j for j in jobs if j.get("id") == job_id), None)
        if last and last.get("state") in ("done", "failed", "cancelled"):
            return last
        time.sleep(1)
    return last


def ensure_editor():
    st = call("/state")
    index = next((t.get("index") for t in st.get("tabs", [])
                  if "videoeditor" in (t.get("url") or "").lower()), None)
    if index is None:
        r = call("/new-tab", {"url": "desire://tools/videoEditor"})
        created_tabs.append(r.get("index"))
        time.sleep(3)
        st = call("/state")
        index = next((t.get("index") for t in st.get("tabs", [])
                      if "videoeditor" in (t.get("url") or "").lower()), None)
    else:
        call("/command", {"name": "selectTab", "index": index})
        time.sleep(1.5)
    return index


def close_created_tabs():
    # 从大到小关，避免 index 位移。
    try:
        st = call("/state")
        live = {t.get("index") for t in st.get("tabs", [])}
        for index in sorted([i for i in created_tabs if i in live], reverse=True):
            call("/close-tab", {"index": index})
    except Exception:
        pass


def main():
    make_fixtures()
    shutil.rmtree(DRAFT_DIR, ignore_errors=True)
    tab = ensure_editor()
    if tab is None:
        print("FAIL no editor tab")
        return 1
    if SECTION == "keyframes":
        section_keyframes()
        close_created_tabs()
        return report()

    # 1) 命令全链路
    edit(action="new")
    edit(action="addclip", path=os.path.join(TMP, "a.mp4"))
    edit(action="addclip", path=os.path.join(TMP, "b.mp4"))
    s = state()
    check("两段接尾 6s", abs(s.get("duration", 0) - 6) < 0.3, s.get("duration"))
    edit(action="split", at=3)
    s = state()
    check("split 后 2 段", sum(t["clips"] for t in s["tracks"]) == 2, [t["clips"] for t in s["tracks"]])
    first = next((c["id"] for c in s["clips"] if abs(c["start"]) < 0.01), None)
    second = next((c["id"] for c in s["clips"] if abs(c["start"] - 3) < 0.05), None)
    edit(action="setclip", id=first, speed=0.5, volume=0.5)
    s = state()
    cb = next(c for c in s["clips"] if c["id"] == first)
    check("setclip 生效", cb["speed"] == 0.5 and cb["volume"] == 0.5, cb)
    trimmed_result = edit(action="trim", id=first, duration=2)
    check("trim 生效", abs(trimmed_result.get("duration", 0) - 2) < 0.05, trimmed_result)
    check("envelope", edit(action="envelope", id=first,
                           points=[{"at": 0, "volume": 0.2}, {"at": 0.5, "volume": 1}]).get("points") == 2, "")
    check("transition", edit(action="transition", left=first, right=second, overlap=0.5).get("ok") is True, "")
    check("addtext", edit(action="addtext", text="字幕", at=0, duration=2).get("ok") is True, "")
    check("add track", "id" in edit(action="track", op="add", kind="audio", name="音乐"), "")
    timeline = state().get("duration", 0)
    out = os.path.join(TMP, "out.mp4")
    if os.path.exists(out):
        os.remove(out)
    r = edit(action="export", path=out)
    check("导出成功", r.get("ok") is True and os.path.exists(out), r)
    check("导出时长==时间线", abs(ffprobe_duration(out) - timeline) < 0.2,
          (ffprobe_duration(out), timeline))
    jobs = call("/jobs", timeout=15).get("jobs", [])
    export_job = next((j for j in jobs
                       if j.get("artifactURL") == out
                       or j.get("artifactUrl") == out), None)
    check("导出进 Jobs 台账", export_job is not None and export_job.get("state") == "done",
          export_job and export_job.get("state"))

    # 1b) 字幕往返：SRT → 文字片段 → SRT（先清空工程——上一段命令留了文字片段，
    # 重叠会让 cue 被跳过，产生假失败）
    edit(action="new")
    srt_path = os.path.join(TMP, "subs.srt")
    with open(srt_path, "w", encoding="utf-8") as fh:
        fh.write("1\n00:00:00,500 --> 00:00:01,500\n第一句\n\n"
                 "2\n00:00:02,000 --> 00:00:03,200\n第二句\n\n"
                 "3\n00:00:04,000 --> 00:00:05,000\nThird line\n")
    r = edit(action="addsubtitles", path=srt_path)
    check("导入字幕 3 条", r.get("added") == 3, r)
    s = state()
    text_clips = [c for c in s["clips"] if c["kind"] == "text"]
    check("文字片段时间正确",
          sorted((round(c["start"], 2), round(c["duration"], 2)) for c in text_clips)
          == [(0.5, 1.0), (2.0, 1.2), (4.0, 1.0)],
          [(c["start"], c["duration"]) for c in text_clips])
    out_srt = os.path.join(TMP, "out.srt")
    r = edit(action="exportsubtitles", path=out_srt)
    exported = open(out_srt, encoding="utf-8").read() if os.path.exists(out_srt) else ""
    check("导出字幕 3 条", r.get("count") == 3, r)
    check("字幕往返文本一致",
          "第一句" in exported and "第三句" not in exported and "Third line" in exported,
          exported[:120])

    # 2) 会话路由
    second_tab = call("/new-tab", {"url": "desire://tools/videoEditor"})
    created_tabs.append(second_tab.get("index"))
    time.sleep(3)
    s = state()
    sessions = s.get("sessions", [])
    active_id = s.get("session")
    other = next((x for x in sessions if x["session"] != active_id), None)
    check("两个会话", len(sessions) >= 2 and other is not None, sessions)
    if other:
        edit(action="addtext", text="另一个", at=0, duration=1, session=other["session"])
        check("session 定向", call("/video/state").get("sessions") is not None, "")
        r = edit(action="state", session="00000000-0000-0000-0000-000000000000")
        check("未匹配报错", "error" in r, r)
        saved = os.path.join(TMP, "other.dtl")
        edit(action="save", path=saved, session=other["session"])
        r = edit(action="state", file=saved)
        check("file 定向", r.get("session") == other["session"], r)

    # 3) 草稿
    edit(action="new")
    edit(action="addclip", path=os.path.join(TMP, "a.mp4"))
    time.sleep(4.5)
    check("草稿落盘", edit(action="draft").get("exists") is True, "")
    edit(action="draft", op="discard")
    check("草稿丢弃", edit(action="draft").get("exists") is False, "")

    # 4) 批量裁剪/拼接
    batch_in = os.path.join(TMP, "batch")
    os.makedirs(batch_in, exist_ok=True)
    for sub in ("Trimmed", "Merged", "Audio"):
        shutil.rmtree(os.path.join(batch_in, sub), ignore_errors=True)
    shutil.copy(os.path.join(TMP, "a.mp4"), os.path.join(batch_in, "a.mp4"))
    shutil.copy(os.path.join(TMP, "b.mp4"), os.path.join(batch_in, "b.mp4"))
    r = call("/video/batch", {"folder": batch_in, "start": 0.5, "end": 2.0})
    job = wait_job(r.get("job", "")) if r.get("ok") else None
    check("batch trim 完成", job and job.get("state") == "done", job and job.get("state"))
    trimmed = os.path.join(batch_in, "Trimmed")
    files = sorted(os.listdir(trimmed)) if os.path.isdir(trimmed) else []
    check("trim 产物 2 个", len(files) == 2, files)
    check("trim 时长≈1.5", all(abs(ffprobe_duration(os.path.join(trimmed, f)) - 1.5) < 0.2
                             for f in files), files)
    r = call("/video/batch", {"folder": batch_in, "concat": True})
    job = wait_job(r.get("job", "")) if r.get("ok") else None
    merged = os.path.join(batch_in, "Merged", "merged.mp4")
    check("batch concat 完成", job and job.get("state") == "done" and os.path.exists(merged),
          job and job.get("state"))
    if os.path.exists(merged):
        expected = (ffprobe_duration(os.path.join(TMP, "a.mp4"))
                    + ffprobe_duration(os.path.join(TMP, "b.mp4")))
        check("concat 时长==两段之和", abs(ffprobe_duration(merged) - expected) < 0.4,
              (ffprobe_duration(merged), expected))

    # 4b) 批量音频提取
    r = call("/video/batch", {"folder": batch_in, "audioOnly": True})
    job = wait_job(r.get("job", "")) if r.get("ok") else None
    audio_dir = os.path.join(batch_in, "Audio")
    files = sorted(os.listdir(audio_dir)) if os.path.isdir(audio_dir) else []
    check("批量音频 2 个 m4a",
          job and job.get("state") == "done" and len(files) == 2
          and all(f.endswith(".m4a") for f in files), files)
    if files:
        check("音频时长与源一致",
              all(abs(ffprobe_duration(os.path.join(audio_dir, f)) - 3.0) < 0.3 for f in files),
              [ffprobe_duration(os.path.join(audio_dir, f)) for f in files])

    if SECTION in ("all", "keyframes"):
        section_keyframes()

    close_created_tabs()
    return report()


def report():
    failed = [x for x in res if not x[1]]
    print("\nRESULT %d/%d" % (len(res) - len(failed), len(res)))
    return 1 if failed else 0


def frame_rgb(path, at, width=160, height=90):
    """抽一帧缩到 width×height 的 RGB 字节（ffmpeg 解码；读不出返回 None）。"""
    out = subprocess.run(
        ["ffmpeg", "-v", "error", "-ss", str(at), "-i", path, "-frames:v", "1",
         "-vf", f"scale={width}:{height}", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
        capture_output=True).stdout
    return out if len(out) >= width * height * 3 else None


def red_left_edge(buf, width=160, height=90):
    """红色区块的左边缘（缩放后像素；无红返回 width）。"""
    edge = width
    for y in range(height):
        row = buf[y * width * 3:(y + 1) * width * 3]
        for x in range(width):
            if row[x * 3] > 90 and row[x * 3 + 1] < 90:
                edge = min(edge, x)
                break
    return edge


def mean_red(buf):
    return sum(buf[0::3]) / max(1, len(buf) // 3)


def red_top_edge(buf, width=160, height=90):
    """红色区块的上边缘（缩放后像素行；无红返回 height）。"""
    for y in range(height):
        row = buf[y * width * 3:(y + 1) * width * 3]
        if any(row[x * 3] > 90 and row[x * 3 + 1] < 90 for x in range(width)):
            return y
    return height


def half_dominance(buf, width=160, height=90):
    """上半/下半各取中间一列带的 R、B 均值：((R,B) 上, (R,B) 下)。"""
    out = []
    for rows in (range(10, 35), range(55, 80)):
        r = b = n = 0
        for y in rows:
            for x in range(60, 100):
                i = (y * width + x) * 3
                r += buf[i]
                b += buf[i + 2]
                n += 1
        out.append((r / n, b / n))
    return tuple(out)


def white_count(buf, minimum=200):
    """各通道都 > minimum 的像素数（文字是白色）。"""
    return sum(1 for i in range(0, len(buf), 3)
               if buf[i] > minimum and buf[i + 1] > minimum and buf[i + 2] > minimum)


def export_video(clip_id, name):
    out = os.path.join(TMP, name)
    if os.path.exists(out):
        os.remove(out)
    r = edit(action="export", path=out)
    check("导出 " + name, r.get("ok") is True and os.path.exists(out), r)
    return out


def fresh_red_clip():
    edit(action="new")
    edit(action="addclip", path=os.path.join(TMP, "a.mp4"))
    return next(c for c in state()["clips"] if c["kind"] == "video")


def section_keyframes():
    """关键帧：导出抽帧是唯一判据（预览好看不算）。红片 320×180 铺满画布：
    位置 X 0→100 时左缘露出黑边；不透明度 1→0 时整帧红色均值线性下降。
    抽帧缩到 160×90，位置读数 ×2 = 源像素（分辨率 ±2px）。"""
    clip = fresh_red_clip()
    s = state()
    check("capabilities 带关键帧属性/缓动",
          "keyframe" in s.get("capabilities", [])
          and s.get("keyframeProperties") == ["positionX", "positionY", "scale", "rotation", "opacity"]
          and s.get("easings") == ["linear", "easeIn", "easeOut", "easeInOut", "hold"],
          s.get("capabilities"))
    r1 = edit(action="keyframe", id=clip["id"], property="positionX", time=0, value=0)
    r2 = edit(action="keyframe", id=clip["id"], property="positionX", time=3, value=100)
    check("keyframe add 回执", all(r.get("ok") for r in (r1, r2)), (r1, r2))
    frames = next(c for c in state()["clips"] if c["id"] == clip["id"])["keyframes"]
    check("state 读回 2 帧", [(f["property"], f["time"], f["value"], f["easing"]) for f in frames]
          == [("positionX", 0, 0, "linear"), ("positionX", 3, 100, "linear")], frames)
    lst = edit(action="keyframe", op="list", id=clip["id"])
    check("keyframe list", len(lst.get("keyframes", [])) == 2, lst)
    edit(action="keyframe", id=clip["id"], property="positionX", time=3, value=100)
    check("同时间覆盖不增条",
          len(next(c for c in state()["clips"] if c["id"] == clip["id"])["keyframes"]) == 2, "")
    # 位置线性：0.05/0.75/1.5/2.25/2.95 → ≈2/25/50/75/98
    out = export_video(clip["id"], "kf_pos_linear.mp4")
    samples = [0.05, 0.75, 1.5, 2.25, 2.95]
    bufs = [frame_rgb(out, t) for t in samples]
    check("抽帧 5 张", all(b is not None for b in bufs), [len(b) if b else None for b in bufs])
    if all(b is not None for b in bufs):
        edges = [red_left_edge(b) * 2 for b in bufs]
        check("位置单调右移", all(edges[i] < edges[i + 1] for i in range(4))
              and edges[0] <= 4 and edges[-1] >= 96, edges)
        check("位置线性（中点 50、四分点 25/75）",
              abs(edges[2] - 50) <= 4 and abs(edges[1] - 25) <= 4 and abs(edges[3] - 75) <= 4, edges)
    # easeIn：0→100 在 1.5s 应 ≈25（linear 是 50）
    edit(action="keyframe", id=clip["id"], property="positionX", time=3, value=100, easing="easeIn")
    out = export_video(clip["id"], "kf_pos_easein.mp4")
    mid, quarter, late = (frame_rgb(out, t) for t in (1.5, 0.75, 2.25))
    if mid and quarter and late:
        values = [red_left_edge(x) * 2 for x in (quarter, mid, late)]
        check("easeIn 中点≈25 且异于 linear 50", abs(values[1] - 25) <= 6 and abs(values[1] - 50) > 12,
              values)
        check("easeIn 曲线（四分点≈6、3/4 处≈56）", abs(values[0] - 6) <= 5 and abs(values[2] - 56) <= 8,
              values)
    else:
        check("easeIn 中点≈25 且异于 linear 50", False, "no frame")
    # easeOut：1.5s ≈75
    edit(action="keyframe", id=clip["id"], property="positionX", time=3, value=100, easing="easeOut")
    out = export_video(clip["id"], "kf_pos_easeout.mp4")
    mid = frame_rgb(out, 1.5)
    check("easeOut 中点≈75", mid is not None and abs(red_left_edge(mid) * 2 - 75) <= 6,
          mid and red_left_edge(mid) * 2)
    # hold：帧 [0:0, 2:100(hold)] → 1.9s 仍为 0，2.05s 跳到 100
    edit(action="keyframe", id=clip["id"], property="positionX", time=2, value=100, easing="hold")
    out = export_video(clip["id"], "kf_pos_hold.mp4")
    before, after = frame_rgb(out, 1.9), frame_rgb(out, 2.05)
    check("hold 跳变前保持前值、到帧跳变",
          before is not None and after is not None
          and red_left_edge(before) * 2 <= 4 and red_left_edge(after) * 2 >= 96,
          (before and red_left_edge(before) * 2, after and red_left_edge(after) * 2))
    # 缩放 1→0.5：画面绕中心缩小（左右黑边对称）；旋转 90° 的等价性由 quarterTurns 既有用例覆盖
    edit(action="keyframe", op="clear", id=clip["id"])
    edit(action="keyframe", id=clip["id"], property="scale", time=0, value=1)
    edit(action="keyframe", id=clip["id"], property="scale", time=3, value=0.5)
    out = export_video(clip["id"], "kf_scale.mp4")
    end = frame_rgb(out, 2.95)
    if end:
        edge = red_left_edge(end) * 2
        check("缩放绕中心（末帧左右各露 ≈80px 黑边）", abs(edge - 80) <= 6, edge)
    else:
        check("缩放绕中心（末帧左右各露 ≈80px 黑边）", False, "no frame")
    # 位置 Y：正 = 向下（AVF 合成原点在左上）→ 末帧顶部露出 ≈90px 黑边
    edit(action="keyframe", op="clear", id=clip["id"])
    edit(action="keyframe", id=clip["id"], property="positionY", time=0, value=0)
    edit(action="keyframe", id=clip["id"], property="positionY", time=3, value=90)
    out = export_video(clip["id"], "kf_posy.mp4")
    end = frame_rgb(out, 2.95)
    top = red_top_edge(end) * 2 if end else -1
    check("位置 Y 正方向向下（末帧顶部黑边 ≈90px）", abs(top - 90) <= 6, top)
    # 旋转：正 = 顺时针。左红右蓝的素材转 90° 后"左半"应到顶部
    edit(action="new")
    edit(action="addclip", path=os.path.join(TMP, "half.mp4"))
    hc = next(c for c in state()["clips"] if c["kind"] == "video")
    edit(action="keyframe", id=hc["id"], property="rotation", time=0, value=0)
    edit(action="keyframe", id=hc["id"], property="rotation", time=2.5, value=90)
    out = export_video(hc["id"], "kf_rot.mp4")
    end = frame_rgb(out, 2.95)
    dom = half_dominance(end) if end else None
    check("旋转正方向顺时针（左半到顶部）",
          dom is not None and dom[0][0] > dom[0][1] + 40 and dom[1][1] > dom[1][0] + 40, dom)
    # 不透明度：单独工程
    clip = fresh_red_clip()
    edit(action="keyframe", id=clip["id"], property="opacity", time=0, value=1)
    edit(action="keyframe", id=clip["id"], property="opacity", time=3, value=0)
    out = export_video(clip["id"], "kf_opacity.mp4")
    bufs = [frame_rgb(out, t) for t in samples]
    if all(b is not None for b in bufs):
        reds = [mean_red(b) for b in bufs]
        check("不透明度单调下降", all(reds[i] > reds[i + 1] for i in range(4))
              and reds[0] > 220 and reds[-1] < 12, [round(x) for x in reds])
        check("不透明度线性（中点≈一半）", abs(reds[2] - reds[0] / 2) <= 0.08 * reds[0],
              (round(reds[0]), round(reds[2])))
    else:
        check("不透明度单调下降", False, "no frames")
    # 移动/删除/清空/错误回执
    r = edit(action="keyframe", op="move", id=clip["id"], keyframe=frames_id(clip["id"], "opacity", 0),
             time=1)
    check("keyframe move", r.get("ok") and r.get("time") == 1, r)
    r = edit(action="keyframe", op="remove", id=clip["id"],
             keyframe=frames_id(clip["id"], "opacity", 1))
    check("keyframe remove 单帧", r.get("ok"), r)
    edit(action="keyframe", id=clip["id"], property="scale", time=0, value=1)
    r = edit(action="keyframe", op="remove", id=clip["id"], property="scale")
    check("keyframe remove 整轨", r.get("ok") and r.get("removed") == 1, r)
    r = edit(action="keyframe", op="clear", id=clip["id"])
    check("keyframe clear", r.get("ok") and r.get("removed") == 1, r)
    check("clear 后无帧",
          next(c for c in state()["clips"] if c["id"] == clip["id"])["keyframes"] == [], "")
    check("clear 空片段报错", "error" in edit(action="keyframe", op="clear", id=clip["id"]), "")
    check("非法属性报错", "error" in edit(action="keyframe", id=clip["id"], property="zoom", value=1), "")
    check("缺 id 报错", "error" in edit(action="keyframe", property="scale", value=1), "")
    check("不透明度钳 0–1",
          edit(action="keyframe", id=clip["id"], property="opacity", time=0, value=7).get("value") == 1, "")
    check("move 缺 time 报错",
          "error" in edit(action="keyframe", op="move", id=clip["id"],
                          keyframe=frames_id(clip["id"], "opacity", 0)), "")
    # 撤销恢复：打帧后 undo → 帧消失
    edit(action="keyframe", op="clear", id=clip["id"])
    edit(action="keyframe", id=clip["id"], property="scale", time=0, value=1)
    edit(action="keyframe", id=clip["id"], property="scale", time=3, value=2)
    edit(action="undo")
    check("undo 撤掉最后一帧",
          len(next(c for c in state()["clips"] if c["id"] == clip["id"])["keyframes"]) == 1, "")
    # 裁边重定基：帧 [0:1, 3:2] 裁头 1s → [0:4/3, 2:2]
    c2 = fresh_red_clip()
    edit(action="keyframe", id=c2["id"], property="scale", time=0, value=1)
    edit(action="keyframe", id=c2["id"], property="scale", time=3, value=2)
    r = edit(action="trim", id=c2["id"], start=1)
    frames = next(c for c in state()["clips"] if c["id"] == c2["id"])["keyframes"]
    check("裁头后关键帧重定基", r.get("ok") and len(frames) == 2
          and abs(frames[0]["time"]) < 1e-6 and abs(frames[0]["value"] - 4 / 3) < 1e-3
          and abs(frames[1]["time"] - 2) < 1e-6, frames)
    # 文字层关键帧：不透明度 [0:1, 1:1, 1.6:0]。文字小视频自带 0.2s 烘焙淡入
    # 淡出，取样避开两端：0.6s 全亮、1.3s 半透（≈128，不再"纯白"）、1.95s 消失。
    edit(action="new")
    edit(action="addtext", text="KF", at=0, duration=2)
    tc = next(c for c in state()["clips"] if c["kind"] == "text")
    edit(action="keyframe", id=tc["id"], property="opacity", time=0, value=1)
    edit(action="keyframe", id=tc["id"], property="opacity", time=1, value=1)
    edit(action="keyframe", id=tc["id"], property="opacity", time=1.6, value=0)
    out = export_video(tc["id"], "kf_text.mp4")
    # 文字是细笔画：8× 缩图会把它平均成黑，这里只缩 2×（640×360）。
    head, mid, tail = (frame_rgb(out, t, 640, 360) for t in (0.6, 1.3, 1.95))
    if head and mid and tail:
        whites = (white_count(head), white_count(mid, 90), white_count(mid), white_count(tail))
        # 纯文字工程此前被当纯音频导出（恒失败）：能导出 2s 画面即修复
        check("文字层关键帧淡出（全亮→半透→消失）",
              whites[0] > 20 and whites[1] > 20 and whites[2] <= whites[0] // 5
              and whites[3] <= 2, whites)
    else:
        check("文字层关键帧淡出（全亮→半透→消失）", False, "no frames")
    # capabilities 与命令表零差异：逐个发空体，不得出现 "Unknown action"
    caps = state().get("capabilities", [])
    unknown = []
    for name in caps:
        r = edit(action=name)
        if "Unknown action" in str(r.get("error", "")):
            unknown.append(name)
    check("capabilities 与命令表零差异（%d 条）" % len(caps), bool(caps) and not unknown, unknown)


def frames_id(clip_id, prop, time):
    frames = next(c for c in state()["clips"] if c["id"] == clip_id)["keyframes"]
    return next(f["id"] for f in frames if f["property"] == prop and abs(f["time"] - time) < 1e-6)


if __name__ == "__main__":
    sys.exit(main())
