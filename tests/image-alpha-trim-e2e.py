#!/usr/bin/env python3
r"""ImagePro 透明边自动裁切 E2E（v0.9.30 ⑥-1）。

8/16bit RGBA 夹具：阈值严格 alpha>threshold/255、极淡 16bit 不降位、padding
夹取、全透明/满幅成功无操作、已有 crop 默认扫描范围与显式全画布重算、失效
revision stale、一次 undo、隐藏图层/对象坐标保留（非破坏 setCrop）、动图拒绝、
ORA 导出按 cropRect 统一画布/图层/mergedimage 并可重载、imagetrim 快照。

前置：封闭实例（run-targeted 起）与 ffmpeg。不占前台。
用法：python3 tests/image-alpha-trim-e2e.py（bash tests/run-targeted.sh image-alpha-trim）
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
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
import zipfile
import zlib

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


def png_chunk(tag, data):
    return (struct.pack(">I", len(data)) + tag + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))


def write_rgba8(path, width, height, pixel_fn):
    rows = bytearray()
    for y in range(height):
        rows.append(0)
        for x in range(width):
            rows += bytes(pixel_fn(x, y))
    png = (b"\x89PNG\r\n\x1a\n"
           + png_chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
           + png_chunk(b"IDAT", zlib.compress(bytes(rows)))
           + png_chunk(b"IEND", b""))
    pathlib.Path(path).write_bytes(png)


def write_rgba16(path, width, height, pixel_fn):
    rows = bytearray()
    for y in range(height):
        rows.append(0)
        for x in range(width):
            rows += struct.pack(">HHHH", *pixel_fn(x, y))
    png = (b"\x89PNG\r\n\x1a\n"
           + png_chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 16, 6, 0, 0, 0))
           + png_chunk(b"IDAT", zlib.compress(bytes(rows)))
           + png_chunk(b"IEND", b""))
    pathlib.Path(path).write_bytes(png)


def png_dims(path):
    data = pathlib.Path(path).read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n" or len(data) < 29:
        return (0, 0, 0)
    w, h, depth = struct.unpack(">IIB", data[16:25])
    return (w, h, depth)


def raw_rgba(path):
    run = subprocess.run([FFMPEG, "-hide_banner", "-loglevel", "error",
                          "-i", str(path), "-f", "rawvideo", "-pix_fmt", "rgba", "-"],
                         capture_output=True, timeout=60)
    return run.stdout


def base_pixels(x, y):
    """20×16：内容矩形 [4,12)×[3,11) 不透明；另有 (2,2) alpha=10 极淡噪点。"""
    if 4 <= x < 12 and 3 <= y < 11:
        return (40 + x * 5, 30 + y * 6, 100, 255)
    if (x, y) == (2, 2):
        return (200, 100, 50, 10)
    return (0, 0, 0, 0)


def open_editor(path):
    call("POST", "/open-file", {"path": str(path)})
    target = pathlib.Path(path).resolve()
    deadline = time.time() + 25
    while time.time() < deadline:
        st = call("GET", "/image/state")
        for entry in st.get("sessions") or []:
            try:
                if pathlib.Path(entry.get("file") or "").resolve() == target:
                    return entry.get("id")
            except Exception:
                pass
        time.sleep(0.3)
    return None


def edit_raw(sid, **body):
    return call("POST", "/image/edit", {"session": sid, **body})


def edit(sid, **body):
    res = edit_raw(sid, **body)
    if res.get("error") or res.get("ok") is False:
        raise RuntimeError(f"edit {body.get('action')}: {res}")
    return res


def trim_preview(sid, threshold=0, padding=0, full=False):
    body = {"action": "trimalpha", "mode": "preview",
            "threshold": threshold, "padding": padding, "fullCanvas": full}
    return edit_raw(sid, **body)


def trim_apply(sid, preview, generation=True):
    body = {"action": "trimalpha", "mode": "apply",
            "expectedRevision": preview.get("revision")}
    if generation:
        body["generation"] = preview.get("generation")
    return edit_raw(sid, **body)


def export_png(sid, path):
    try:
        path.unlink()
    except FileNotFoundError:
        pass
    res = edit_raw(sid, action="export", path=str(path), format="png")
    return res, png_dims(path) if pathlib.Path(path).is_file() else (0, 0, 0)


def history_count(sid):
    return len(edit(sid, action="state").get("history") or [])


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-trim-"))
    try:
        base_png = folder / "base.png"
        write_rgba8(base_png, 20, 16, base_pixels)
        sid = open_editor(base_png)
        ok("打开 20×16 RGBA8 编辑器会话", bool(sid), sid)
        if not sid:
            return 1
        st = edit(sid, action="state")
        ok("初始画布 20×16 且 8bit sRGB",
           st.get("width") == 20 and st.get("height") == 16
           and (st.get("pixelFormat") or {}).get("bitDepth") == 8, st.get("pixelFormat"))

        # 阈值语义：alpha > threshold/255 严格；极淡 (2,2) alpha10。
        p0 = trim_preview(sid, threshold=0)
        p10 = trim_preview(sid, threshold=10)
        p254 = trim_preview(sid, threshold=254)
        ok("阈值 0 包含 alpha10 噪点；阈值 10 排除（严格大于）；阈值 254 保留不透明 255",
           p0.get("ok") is True and p0.get("status") == "changed"
           and p0.get("suggestedCrop") == [2, 2, 10, 9]
           and p10.get("ok") is True and p10.get("status") == "changed"
           and p10.get("suggestedCrop") == [4, 3, 8, 8]
           and p10.get("contentRect") == [4, 3, 8, 8]
           and p10.get("outputWidth") == 8 and p10.get("outputHeight") == 8
           and p10.get("scanRect") == [0, 0, 20, 16]
           and p254.get("ok") is True and p254.get("suggestedCrop") == [4, 3, 8, 8],
           (p0, p10, p254))
        ok("预览回执带 revision/generation，画布尺寸不变",
           isinstance(p10.get("revision"), int)
           and isinstance(p10.get("generation"), int) and p10.get("generation") >= 1
           and p10.get("canvasWidth") == 20 and p10.get("canvasHeight") == 16,
           p10)
        bad_threshold = trim_preview(sid, threshold=255)
        bad_pad = trim_preview(sid, padding=1025)
        bad_neg = trim_preview(sid, threshold=-1)
        bad_thr_type = edit_raw(sid, action="trimalpha", mode="preview", threshold=True)
        ok("非法阈值/边距/布尔被拒且带错误码",
           bad_threshold.get("code") == "invalid-threshold"
           and bad_neg.get("code") == "invalid-threshold"
           and bad_pad.get("code") == "invalid-padding"
           and bad_thr_type.get("code") == "invalid-threshold",
           (bad_threshold, bad_pad, bad_neg, bad_thr_type))

        # padding 扩展并夹取。
        pad2 = trim_preview(sid, threshold=10, padding=2)
        pad10 = trim_preview(sid, threshold=10, padding=10)
        ok("padding 2 扩展内容边界；大 padding 夹到整画布成为 unchanged",
           pad2.get("suggestedCrop") == [2, 1, 12, 12]
           and pad2.get("status") == "changed"
           and pad10.get("status") == "unchanged"
           and pad10.get("suggestedCrop") in (None, [])
           and pad10.get("outputWidth") == 20 and pad10.get("outputHeight") == 16,
           (pad2, pad10))

        # stale：expectedRevision 不符 / 预览后文档编辑。
        fresh = trim_preview(sid, threshold=10)
        hist0 = history_count(sid)
        stale_rev = trim_apply(sid, {**fresh, "revision": fresh["revision"] + 50})
        ok("expectedRevision 不符返回 stale 且不改历史",
           stale_rev.get("code") == "stale" and history_count(sid) == hist0, stale_rev)
        edit(sid, action="setcrop", rect=[0, 0, 19, 15])
        stale_after_edit = trim_apply(sid, fresh)
        _, dims = export_png(sid, folder / "stale-ext.png")
        ok("预览后文档编辑：旧预览 apply 返回 stale 且不覆盖现有裁切",
           stale_after_edit.get("code") == "stale" and dims[:2] == (19, 15),
           (stale_after_edit, dims))
        edit(sid, action="undo")
        _, dims = export_png(sid, folder / "after-undo-ext.png")
        ok("撤销外部裁切回到 20×16", dims[:2] == (20, 16), dims)

        # 正常应用 + 像素内容对照。
        prev = trim_preview(sid, threshold=10)
        hist_before_apply = history_count(sid)
        applied = trim_apply(sid, prev)
        _, dims = export_png(sid, folder / "trimmed.png")
        raw = raw_rgba(folder / "trimmed.png")
        ok("应用建议裁切：crop [4,3,8,8]、导出 8×8、一步历史",
           applied.get("ok") is True and applied.get("applied") is True
           and applied.get("status") == "changed"
           and applied.get("crop") == [4, 3, 8, 8]
           and applied.get("outputWidth") == 8 and applied.get("outputHeight") == 8
           and dims[:2] == (8, 8)
           and history_count(sid) == hist_before_apply + 1, (applied, dims))
        expected_raw = bytearray()
        for y in range(3, 11):
            for x in range(4, 12):
                expected_raw += bytes(base_pixels(x, y))
        max_diff = -1
        alpha_ok = False
        if len(raw) == 8 * 8 * 4 and len(expected_raw) == len(raw):
            alpha_ok = all(raw[i] == 255 for i in range(3, len(raw), 4))
            max_diff = max(abs(a - b) for a, b in zip(raw, expected_raw))
        ok("裁后像素与原图对应像素一致（透明度/颜色，容差 2）",
           alpha_ok and 0 <= max_diff <= 2, (len(raw), alpha_ok, max_diff))

        # 已有 crop：默认范围是当前 crop → 内容满幅 unchanged；apply 成功无操作无 undo。
        same = trim_preview(sid, threshold=10)
        hist_same = history_count(sid)
        noop = trim_apply(sid, same)
        ok("已有 crop 默认仅扫描当前范围：满幅内容 unchanged；apply 无操作不新增 undo",
           same.get("status") == "unchanged"
           and same.get("scanRect") == [4, 3, 8, 8]
           and same.get("suggestedCrop") == [4, 3, 8, 8]
           and same.get("outputWidth") == 8
           and noop.get("ok") is True and noop.get("applied") is False
           and noop.get("status") == "unchanged"
           and history_count(sid) == hist_same, (same, noop))

        # 显式全画布重算：发现旧 crop 外的极淡噪点，替换裁切；一次 undo 回旧 crop。
        full = trim_preview(sid, threshold=0, full=True)
        full_apply = trim_apply(sid, full)
        _, dims = export_png(sid, folder / "full-recompute.png")
        ok("全画布重算发现裁切外极淡内容并替换旧 crop",
           full.get("status") == "changed"
           and full.get("suggestedCrop") == [2, 2, 10, 9]
           and full_apply.get("ok") is True and full_apply.get("applied") is True
           and full_apply.get("crop") == [2, 2, 10, 9]
           and dims[:2] == (10, 9), (full, full_apply, dims))
        edit(sid, action="undo")
        _, dims = export_png(sid, folder / "undo-full.png")
        ok("一次 undo 回到此前 [4,3,8,8] 裁切",
           dims[:2] == (8, 8), dims)

        # 隐藏图层不参与边界；裁切非破坏保留对象/蒙版数据。
        edit(sid, action="setcrop", rect=None)
        edit(sid, action="layer", op="add", name="Hidden")
        edit(sid, action="move", dx=2, dy=1)
        edit(sid, action="fill", color="#FFFFFFFF")
        edit(sid, action="layer", op="visible", visible=False)
        st_hidden = edit(sid, action="state")
        hidden_before = next((l for l in st_hidden.get("layers") or []
                              if l.get("name") == "Hidden"), {})
        hidden_prev = trim_preview(sid, threshold=10)
        hidden_apply = trim_apply(sid, hidden_prev)
        hidden_state = edit(sid, action="state")
        hidden_now = next((l for l in hidden_state.get("layers") or []
                           if l.get("name") == "Hidden"), {})
        _, dims = export_png(sid, folder / "hidden-cropped.png")
        ok("隐藏图层不决定裁切边界；应用后图层参数/位置保留",
           hidden_prev.get("status") == "changed"
           and hidden_prev.get("suggestedCrop") == [4, 3, 8, 8]
           and hidden_apply.get("applied") is True
           and dims[:2] == (8, 8)
           and hidden_now.get("visible") is False
           and abs(hidden_now.get("offsetX", 0) - 2) <= 0.01
           and abs(hidden_now.get("offsetY", 0) - 1) <= 0.01
           and hidden_now.get("opacity") == hidden_before.get("opacity"),
           (hidden_prev, hidden_now, dims))
        edit(sid, action="undo")
        edit(sid, action="layer", op="visible", visible=True)
        _, dims = export_png(sid, folder / "hidden-restored.png")
        raw = raw_rgba(folder / "hidden-restored.png")
        covered = tuple(raw[(5 * 20 + 5) * 4:(5 * 20 + 5) * 4 + 4]) if len(raw) == 20 * 16 * 4 else ()
        ok("撤销裁切并显示隐藏图层后原画布与隐藏层像素完整（非破坏 setCrop）",
           dims[:2] == (20, 16) and len(raw) == 20 * 16 * 4
           and covered == (255, 255, 255, 255), (dims, len(raw), covered))

        # 全透明 = no-content 成功无操作；不透明满幅 = unchanged。
        clear_png = folder / "clear.png"
        write_rgba8(clear_png, 12, 10, lambda x, y: (0, 0, 0, 0))
        clear_sid = open_editor(clear_png)
        ok("打开全透明画布", bool(clear_sid), clear_sid)
        if clear_sid:
            hist_c = history_count(clear_sid)
            cp = trim_preview(clear_sid)
            ca = trim_apply(clear_sid, cp)
            _, cdim = export_png(clear_sid, folder / "clear-out.png")
            craw = raw_rgba(folder / "clear-out.png")
            ok("全透明画布：no-content 保持原画布、成功无操作无 undo",
               cp.get("ok") is True and cp.get("status") == "no-content"
               and cp.get("contentRect") in (None, [])
               and cp.get("outputWidth") == 12 and cp.get("outputHeight") == 10
               and ca.get("ok") is True and ca.get("applied") is False
               and history_count(clear_sid) == hist_c
               and cdim[:2] == (12, 10)
               and len(craw) == 12 * 10 * 4 and all(craw[i] == 0 for i in range(3, len(craw), 4)),
               (cp, ca, cdim))
        opaque_png = folder / "opaque.png"
        write_rgba8(opaque_png, 10, 8, lambda x, y: (255, 0, 0, 255))
        opaque_sid = open_editor(opaque_png)
        ok("打开不透明满幅画布", bool(opaque_sid), opaque_sid)
        if opaque_sid:
            op = trim_preview(opaque_sid, threshold=10)
            oa = trim_apply(opaque_sid, op)
            _, odim = export_png(opaque_sid, folder / "opaque-out.png")
            ok("不透明满幅：unchanged、suggestedCrop nil、无操作无 undo",
               op.get("status") == "unchanged" and op.get("suggestedCrop") in (None, [])
               and op.get("outputWidth") == 10 and op.get("outputHeight") == 8
               and oa.get("ok") is True and oa.get("applied") is False
               and odim[:2] == (10, 8), (op, oa, odim))

        # 16bit 极淡边不能先转 8bit。
        rgba16_png = folder / "faint16.png"
        def p16(x, y):
            if 5 <= x < 8 and 4 <= y < 7:
                return (65535, 20000, 1000, 65535)
            if (x, y) == (1, 1):
                return (65535, 0, 0, 1)  # 极淡：转 8bit 会舍入为 0
            return (0, 0, 0, 0)
        write_rgba16(rgba16_png, 12, 10, p16)
        s16 = open_editor(rgba16_png)
        ok("打开 16bit RGBA 画布", bool(s16), s16)
        if s16:
            st16 = edit(s16, action="state")
            bit16 = (st16.get("pixelFormat") or {}).get("bitDepth")
            p16res = trim_preview(s16, threshold=0)
            ok("16bit 极淡 alpha=1 像素在阈值 0 仍判定为内容（不降 8bit）",
               bit16 == 16 and p16res.get("ok") is True
               and p16res.get("status") == "changed"
               and p16res.get("suggestedCrop") == [1, 1, 7, 6],
               (st16.get("pixelFormat"), p16res))

        # 动图拒绝。
        frames = []
        for i, color in enumerate(((255, 0, 0, 255), (0, 0, 255, 255)), start=1):
            p = folder / ("anim%d.png" % i)
            write_rgba8(p, 8, 8, lambda x, y, c=color: c)
            frames.append(p)
        gif_path = folder / "anim.gif"
        made = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-framerate", "5", "-start_number", "1",
            "-i", str(folder / "anim%d.png"),
            "-vf", "split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse",
            str(gif_path)], capture_output=True, text=True, timeout=60)
        anim_sid = open_editor(gif_path) if gif_path.is_file() else None
        if anim_sid:
            st_anim = edit(anim_sid, action="state")
            anim_prev = trim_preview(anim_sid, threshold=0)
            anim_apply = edit_raw(anim_sid, action="trimalpha", mode="apply",
                                  expectedRevision=st_anim.get("revision", 0))
            ok("动图文档拒绝裁切（preview/apply 均 unsupported-animation，不改文档）",
               (st_anim.get("frameSequenceCount") or 0) > 1
               and anim_prev.get("code") == "unsupported-animation"
               and anim_apply.get("code") == "unsupported-animation"
               and edit(anim_sid, action="state").get("width") == 8,
               (made.stderr[-120:], st_anim.get("frameSequenceCount"), anim_prev, anim_apply))
        else:
            ok("动图文档拒绝裁切（preview/apply 均 unsupported-animation，不改文档）", False,
               made.stderr[-200:])

        # ORA 导出消费 cropRect：stack 画布、图层 PNG、mergedimage 与重载尺寸一致。
        ora_src = folder / "ora-src.png"
        write_rgba8(ora_src, 20, 16, base_pixels)
        ora_sid = open_editor(ora_src)
        ok("打开 ORA 裁切夹具", bool(ora_sid), ora_sid)
        if ora_sid:
            ora_prev = trim_preview(ora_sid, threshold=10)
            ora_trim = trim_apply(ora_sid, ora_prev)
            edit(ora_sid, action="layer", op="add", name="Overlay")
            edit(ora_sid, action="fill", color="#0000FFFF")
            edit(ora_sid, action="move", dx=2, dy=1)
            ora_path = folder / "cropped.ora"
            ora_res = edit(ora_sid, action="export", path=str(ora_path), format="ora")
            stack = {}
            layer_dims = []
            merged_dims = (0, 0, 0)
            layer_names = []
            if ora_path.is_file():
                with zipfile.ZipFile(ora_path) as zf:
                    root = ET.fromstring(zf.read("stack.xml"))
                    stack = root.attrib
                    for el in root.findall(".//layer"):
                        layer_names.append(el.get("name"))
                        png_bytes = zf.read(el.get("src"))
                        tmp = folder / ("z-" + pathlib.Path(el.get("src")).name)
                        tmp.write_bytes(png_bytes)
                        layer_dims.append(png_dims(tmp)[:2])
                    mp = folder / "z-merged.png"
                    mp.write_bytes(zf.read("mergedimage.png"))
                    merged_dims = png_dims(mp)
            ok("ORA 导出按 cropRect 裁：stack 画布/图层 PNG/mergedimage 均 8×8",
               ora_trim.get("applied") is True and ora_res.get("ok") is True
               and stack.get("w") == "8" and stack.get("h") == "8"
               and set(layer_names) >= {"ora-src.png", "Overlay"}
               and layer_dims and all(d == (8, 8) for d in layer_dims)
               and merged_dims[:2] == (8, 8),
               (stack, layer_names, layer_dims, merged_dims, ora_res))
            reopened = open_editor(ora_path)
            if reopened:
                rst = edit(reopened, action="state")
                _, rdim = export_png(reopened, folder / "ora-reopen.png")
                ok("ORA 裁切结果重新导入为 8×8 且图层保留、导出尺寸一致",
                   rst.get("width") == 8 and rst.get("height") == 8
                   and {l.get("name") for l in rst.get("layers") or []} >= {"ora-src.png", "Overlay"}
                   and rdim[:2] == (8, 8), (rst.get("layers"), rdim))
            else:
                ok("ORA 裁切结果重新导入为 8×8 且图层保留、导出尺寸一致", False)

        shot = call("GET", "/panel/snapshot?name=imagetrim", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("imagetrim 预览面板离屏快照拍得出来",
           shot_path.is_file() and shot_path.stat().st_size > 1000
           and shot.get("status") == "changed"
           and shot.get("outputWidth") == 100 and shot.get("outputHeight") == 74, shot)
    finally:
        shutil.rmtree(folder, ignore_errors=True)
    failed = [label for label, good in checks if not good]
    print(f"\nImagePro 透明边自动裁切 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
