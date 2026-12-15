#!/usr/bin/env python3
r"""调色 3D LUT 烘焙导出 + 跨片段批量复用 E2E（v0.9.28 ⑤-1）。

色块 PNG → VideoPro：滑杆调色 → exportlut 生成 .cube（头/行数/order/.bak）→
原 grade 不变；重导入烘焙 LUT 回放与原调色帧色差阈值；已有 LUT + 滑杆混合后
再烘焙回放；全中性/非法维度拒绝；applylut ids/allVideoClips 保留滑杆/预设、
一步 undo、未知 id/坏 LUT 不部分写；allVideoClips 跳过文字片段。

用法：python3 tests/video-lut-export-e2e.py（bash tests/run-targeted.sh video-lut-export）
前置：封闭实例（run-targeted 起）与 ffmpeg。不占前台。
"""
import json
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
import uuid
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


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


def vedit(body, timeout=120):
    return call("POST", "/video/edit", body, timeout=timeout)


def state():
    return vedit({"action": "state"})


def clip_by_id(clips, clip_id):
    return next((c for c in clips if c.get("id") == clip_id), None)


def png_chunk(tag, data):
    return (struct.pack(">I", len(data)) + tag + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))


def make_chart_png(path, width=320, height=180):
    rows = []
    for y in range(height):
        row = bytearray([0])
        for x in range(width):
            if x < width // 2 and y < height // 2:
                r, g, b = 210, 60, 40
            elif x >= width // 2 and y < height // 2:
                r, g, b = 40, 120, 210
            elif x < width // 2:
                r, g, b = 60, 195, 85
            else:
                r = int(40 + 180 * x / max(1, width - 1))
                g = int(30 + 190 * y / max(1, height - 1))
                b = int(60 + 150 * (width - 1 - x) / max(1, width - 1))
            row += bytes((r, g, b))
        rows.append(bytes(row))
    raw = (b"\x89PNG\r\n\x1a\n"
           + png_chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
           + png_chunk(b"IDAT", zlib.compress(b"".join(rows)))
           + png_chunk(b"IEND", b""))
    pathlib.Path(path).write_bytes(raw)


def write_swap_cube(path):
    swap = ["LUT_3D_SIZE 2", "0 0 0", "0 0 1", "0 1 0", "0 1 1",
            "1 0 0", "1 0 1", "1 1 0", "1 1 1"]
    pathlib.Path(path).write_text('TITLE "swap-rb"\n' + "\n".join(swap) + "\n",
                                  encoding="utf-8")


def rgb_bytes(path):
    out = subprocess.run([FFMPEG, "-v", "error", "-i", str(path), "-frames:v", "1",
                          "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                         capture_output=True, timeout=60)
    return out.stdout


def mean_abs_diff(a, b):
    n = min(len(a), len(b))
    if n == 0:
        return 999.0
    return round(sum(abs(a[i] - b[i]) for i in range(n)) / n, 2)


def export_frame(path, clip_id=None):
    if path.exists():
        path.unlink()
    body = {"action": "frame", "at": 0.5, "outPath": str(path)}
    r = vedit(body)
    return r, (rgb_bytes(path) if path.exists() else b"")


def data_lines(path):
    return [line for line in pathlib.Path(path).read_text(encoding="utf-8").splitlines()
            if line.strip()]


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated":
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-lut-export-"))
    chart = folder / "chart.png"
    swap_cube = folder / "swap_rb.cube"
    bad_cube = folder / "bad.cube"
    lut1 = folder / "grade1.cube"
    lut2 = folder / "grade2.cube"
    lut33 = folder / "grade33.cube"
    tab_index = None
    try:
        make_chart_png(chart)
        write_swap_cube(swap_cube)
        bad_cube.write_text("LUT_3D_SIZE 2\n0 0\n", encoding="utf-8")
        opened = call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        tab_index = opened.get("index")
        deadline = time.time() + 25
        ready = False
        st = {}
        while time.time() < deadline:
            st = state()
            if st.get("ok") is True:
                ready = True
                break
            time.sleep(0.3)
        ok("打开 VideoPro 就绪且 capabilities 含 color",
           ready and "color" in (st.get("capabilities") or []), st.get("capabilities"))
        if not ready:
            return 1

        # ---- 项目 A：滑杆调色 → 烘焙导出 → 回放色差 ----
        vedit({"action": "new"})
        added = vedit({"action": "addimage", "path": str(chart), "duration": 1.0})
        clips = state().get("clips") or []
        clip = next((c for c in clips if c.get("kind") == "video"), None)
        clip_id = clip.get("id") if clip else None
        ok("创建图片片段（初始无调色）",
           added.get("ok") is True and clip is not None and not clip.get("color"),
           (added, clip))
        if not clip_id:
            return 1

        neutral_out = folder / "neutral.cube"
        neutral = vedit({"action": "color", "op": "exportlut", "id": clip_id,
                         "path": str(neutral_out)})
        ok("全中性 grade 拒绝导出且不落文件",
           neutral.get("ok") is not True
           and "grade" in str(neutral.get("error", "")).lower()
           and not neutral_out.exists(),
           neutral)

        r_plain, plain = export_frame(folder / "plain.png")
        ok("基线帧可导出", r_plain.get("ok") is True and len(plain) > 0, r_plain)

        set_grade = vedit({"action": "color", "op": "set", "id": clip_id,
                           "exposure": 0.45, "contrast": 0.18,
                           "saturation": 0.22, "warmth": 0.15})
        before_color = clip_by_id(state().get("clips") or [], clip_id).get("color")
        r_direct, direct1 = export_frame(folder / "direct1.png")
        ok("滑杆调色生效且直接导出帧与基线明显不同",
           set_grade.get("ok") is True
           and before_color and abs(before_color.get("exposure", 0) - 0.45) < 1e-6
           and r_direct.get("ok") is True
           and mean_abs_diff(plain, direct1) > 4.0,
           (set_grade, mean_abs_diff(plain, direct1)))

        lut1.write_text("old-cube-content", encoding="utf-8")
        exported = vedit({"action": "color", "op": "exportlut", "id": clip_id,
                          "path": str(lut1), "dimension": 17,
                          "title": " E2E \"Grade\"\n1 "})
        after_export_color = clip_by_id(state().get("clips") or [], clip_id).get("color")
        lines1 = data_lines(lut1) if lut1.exists() else []
        header_lines = {line.split()[0] for line in lines1 if line and not line[0].isdigit()
                        and not line.startswith("-")}
        ok("exportlut 生成 17³ .cube 头/数据行/TITLE 清理",
           exported.get("ok") is True and exported.get("dimension") == 17
           and exported.get("path") == str(lut1) and (exported.get("bytes") or 0) > 0
           and lines1[0] == 'TITLE "E2E Grade 1"'
           and "LUT_3D_SIZE 17" in lines1
           and "DOMAIN_MIN 0 0 0" in lines1
           and "DOMAIN_MAX 1 1 1" in lines1
           and len(lines1) == 4913 + 4,
           {"exported": exported, "head": lines1[:5], "count": len(lines1)})
        bak = pathlib.Path(str(lut1) + ".bak")
        ok("覆盖既有目标前写 .bak，且导出不改片段原 grade",
           bak.is_file() and bak.read_text(encoding="utf-8") == "old-cube-content"
           and after_export_color == before_color,
           {"bak": bak.is_file(), "before": before_color, "after": after_export_color})

        vedit({"action": "color", "op": "clear", "id": clip_id})
        imported = vedit({"action": "color", "op": "lut", "id": clip_id,
                          "path": str(lut1)})
        color_lut = clip_by_id(state().get("clips") or [], clip_id).get("color") or {}
        r_baked, baked1 = export_frame(folder / "baked1.png")
        diff1 = mean_abs_diff(direct1, baked1)
        ok("重导入烘焙 LUT 回放与原调色色差在阈值内（≤10/255）",
           imported.get("ok") is True
           and "VideoProLUTs" in (color_lut.get("lut") or "")
           and color_lut.get("lutIntensity") == 1
           and r_baked.get("ok") is True and diff1 <= 10.0,
           f"diff={diff1} color={color_lut}")

        # ---- 项目 A：已有 LUT + 滑杆混合烘焙 ----
        vedit({"action": "color", "op": "clear", "id": clip_id})
        vedit({"action": "color", "op": "lut", "id": clip_id, "path": str(swap_cube)})
        vedit({"action": "color", "op": "set", "id": clip_id,
               "exposure": 0.3, "lutIntensity": 0.6})
        mix_state = clip_by_id(state().get("clips") or [], clip_id).get("color") or {}
        r_direct2, direct2 = export_frame(folder / "direct2.png")
        ok("已有 LUT + 滑杆混合设置生效",
           r_direct2.get("ok") is True
           and abs((mix_state.get("exposure") or 0) - 0.3) < 1e-6
           and abs((mix_state.get("lutIntensity") or 0) - 0.6) < 1e-6
           and "VideoProLUTs" in (mix_state.get("lut") or ""),
           mix_state)

        exported2 = vedit({"action": "color", "op": "exportlut", "id": clip_id,
                           "path": str(lut2), "dimension": 17,
                           "title": "E2E Grade 2"})
        mixed_after = clip_by_id(state().get("clips") or [], clip_id).get("color") or {}
        vedit({"action": "color", "op": "clear", "id": clip_id})
        vedit({"action": "color", "op": "lut", "id": clip_id, "path": str(lut2)})
        r_baked2, baked2 = export_frame(folder / "baked2.png")
        diff2 = mean_abs_diff(direct2, baked2)
        ok("包含已有 LUT 混合的烘焙回放色差在阈值内（≤10/255）且不改原 grade",
           exported2.get("ok") is True and diff2 <= 10.0
           and abs((mixed_after.get("lutIntensity") or 0) - 0.6) < 1e-6
           and "VideoProLUTs" in (mixed_after.get("lut") or ""),
           f"diff={diff2} exported={exported2} mixed={mixed_after}")

        exported33 = vedit({"action": "color", "op": "exportlut", "id": clip_id,
                            "path": str(lut33), "dimension": 33,
                            "title": "E2E 33"})
        lines33 = data_lines(lut33) if lut33.exists() else []
        ok("支持 dimension=33（LUT_3D_SIZE 33 / 35937 数据行）",
           exported33.get("ok") is True and exported33.get("dimension") == 33
           and "LUT_3D_SIZE 33" in lines33
           and len(lines33) == 33 ** 3 + 4,
           {"exported": exported33, "count": len(lines33)})

        bad_dim_out = folder / "bad_dim.cube"
        bad_dim = vedit({"action": "color", "op": "exportlut", "id": clip_id,
                         "path": str(bad_dim_out), "dimension": 1})
        ok("非法 dimension 拒绝导出且不落文件",
           bad_dim.get("ok") is not True
           and "dimension" in str(bad_dim.get("error", "")).lower()
           and not bad_dim_out.exists(),
           bad_dim)

        # ---- 项目 B：applylut 批量/一步 undo/校验 ----
        vedit({"action": "new"})
        a1 = vedit({"action": "addimage", "path": str(chart), "at": 0,
                    "duration": 1})
        a2 = vedit({"action": "addimage", "path": str(chart), "at": 1,
                    "duration": 1})
        text_added = vedit({"action": "addtext", "text": "Label", "at": 0,
                            "duration": 1})
        clips_b = state().get("clips") or []
        video_clips = [c for c in clips_b if c.get("kind") == "video"]
        text_clips = [c for c in clips_b if c.get("kind") == "text"]
        ok("批量项目含两条视频轨图片片段与一条文字片段",
           a1.get("ok") is True and a2.get("ok") is True and text_added.get("ok") is True
           and len(video_clips) == 2 and len(text_clips) == 1,
           (a1, a2, text_added, clips_b))
        if len(video_clips) != 2:
            return 1
        id1, id2 = video_clips[0]["id"], video_clips[1]["id"]
        text_id = text_clips[0]["id"]
        vedit({"action": "color", "op": "set", "id": id1, "exposure": 0.4})
        vedit({"action": "color", "op": "preset", "id": id2, "name": "mono"})

        applied = vedit({"action": "color", "op": "applylut", "path": str(lut1),
                         "ids": [id1, id2]})
        clips_c = state().get("clips") or []
        c1 = (clip_by_id(clips_c, id1) or {}).get("color") or {}
        c2 = (clip_by_id(clips_c, id2) or {}).get("color") or {}
        ct = (clip_by_id(clips_c, text_id) or {}).get("color")
        ok("applylut ids 两条片段：同 LUT/intensity=1、保留滑杆/预设、不碰文字片段",
           applied.get("ok") is True and applied.get("updated") == 2
           and c1.get("lut") == c2.get("lut")
           and "VideoProLUTs" in (c1.get("lut") or "")
           and c1.get("lutIntensity") == 1 and c2.get("lutIntensity") == 1
           and abs((c1.get("exposure") or 0) - 0.4) < 1e-6
           and c2.get("preset") == "mono" and not ct,
           (applied, c1, c2, ct))

        vedit({"action": "undo"})
        clips_u = state().get("clips") or []
        u1 = (clip_by_id(clips_u, id1) or {}).get("color") or {}
        u2 = (clip_by_id(clips_u, id2) or {}).get("color") or {}
        ok("一步 undo 恢复两条片段 applylut 前状态",
           not (u1.get("lut") or "") and not (u2.get("lut") or "")
           and abs((u1.get("exposure") or 0) - 0.4) < 1e-6
           and u2.get("preset") == "mono",
           (u1, u2))

        applied_all = vedit({"action": "color", "op": "applylut", "path": str(lut1),
                             "allVideoClips": True})
        clips_all = state().get("clips") or []
        av1 = (clip_by_id(clips_all, id1) or {}).get("color") or {}
        av2 = (clip_by_id(clips_all, id2) or {}).get("color") or {}
        atext = (clip_by_id(clips_all, text_id) or {}).get("color")
        ok("applylut allVideoClips 套所有视频片段并跳过文字片段",
           applied_all.get("ok") is True and applied_all.get("updated") == 2
           and av1.get("lut") == av2.get("lut") and not atext,
           (applied_all, av1, av2, atext))
        vedit({"action": "undo"})

        valid_uuid = str(uuid.uuid4())
        both = vedit({"action": "color", "op": "applylut", "path": str(lut1),
                      "ids": [id1], "allVideoClips": True})
        neither = vedit({"action": "color", "op": "applylut", "path": str(lut1)})
        unknown = vedit({"action": "color", "op": "applylut", "path": str(lut1),
                         "ids": [id1, valid_uuid]})
        empty_ids = vedit({"action": "color", "op": "applylut", "path": str(lut1),
                           "ids": []})
        bad_lut = vedit({"action": "color", "op": "applylut", "path": str(bad_cube),
                         "ids": [id1]})
        missing = vedit({"action": "color", "op": "applylut",
                         "path": str(folder / "nope.cube"), "ids": [id1]})
        clips_v = state().get("clips") or []
        v1 = (clip_by_id(clips_v, id1) or {}).get("color") or {}
        ok("applylut 拒绝互斥/缺参/未知 id/空 ids/坏 LUT/缺失文件且不部分写",
           all(r.get("ok") is not True for r in (both, neither, unknown,
                                                 empty_ids, bad_lut, missing))
           and not (v1.get("lut") or "")
           and abs((v1.get("exposure") or 0) - 0.4) < 1e-6,
           (both, neither, unknown, empty_ids, bad_lut, missing, v1))
    finally:
        shutil.rmtree(folder, ignore_errors=True)
        if tab_index is not None:
            try:
                call("POST", "/close-tab", {"index": tab_index})
            except Exception:
                pass
    failed = [label for label, good in checks if not good]
    print(f"\nLUT 烘焙导出/批量复用 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
