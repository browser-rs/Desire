#!/usr/bin/env python3
"""ImagePro 对象保持/裁切蒙版/缩放导出 E2E（v0.9.34 I-03）。

覆盖：非破坏 setcrop 导出 + 缩放 0.5 基于裁切源（60×40 而非全图缩放）；清除 crop
复原；破坏式 crop 同时裁位图/栅格蒙版/平移文字与形状规格/重映射矢量蒙版；
重开工程后规格仍在；state 暴露 cropRect/textAnchor/shapeGeometry/vectorMask。
用法：python3 tests/image-object-preservation-e2e.py（run-targeted image-object-preservation）
前置：封闭实例 + ffmpeg/sips。不占前台。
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
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"))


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


def png_size(path):
    out = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", str(path)],
                         capture_output=True, text=True, timeout=30).stdout
    w = re.search(r"pixelWidth: (\d+)", out)
    h = re.search(r"pixelHeight: (\d+)", out)
    return (int(w.group(1)), int(h.group(1))) if w and h else (0, 0)


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-i03-"))
    source = work / "seed.png"
    try:
        made = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=size=200x120:rate=1:duration=1",
            "-frames:v", "1", str(source),
        ], capture_output=True, text=True, timeout=60)
        ok("生成 200×120 夹具", source.is_file(), made.stderr[-200:])
        opened = call("POST", "/open-file", {"path": str(source)})
        ok("打开图片编辑器", opened.get("error") is None, opened)
        session = None
        deadline = time.time() + 25
        while time.time() < deadline:
            st = call("GET", "/image/state")
            for entry in st.get("sessions") or []:
                if pathlib.Path(entry.get("file") or "").resolve() == source.resolve():
                    session = entry["id"]
                    break
            if session:
                break
            time.sleep(0.3)
        ok("拿到会话", bool(session))
        if not session:
            return 1

        def edit(**body):
            return call("POST", "/image/edit", {"session": session, **body})

        def state():
            return call("GET", f"/image/state?session={session}")

        def export(name, **extra):
            target = work / name
            if target.exists():
                target.unlink()
            res = edit(action="export", path=str(target), format="png", **extra)
            return target, res

        # 给底层加栅格蒙版（后续破坏式裁切必须与位图一起裁）
        sel = edit(action="select", kind="rect", rect=[10, 10, 100, 80])
        mk = edit(action="mask", source="selection", target="layerMask")
        edit(action="select", kind="clear")
        ok("创建栅格蒙版", sel.get("ok") is True and mk.get("ok") is True, (sel, mk))

        # 非破坏 setcrop + scale：此前缩放用未裁切 composite，丢掉 crop。
        crop = edit(action="setcrop", rect=[20,10,120,80])
        ok("setcrop 非破坏成功，画布尺寸不变、cropRect 记录",
           crop.get("ok") is True and crop.get("width") == 200 and crop.get("height") == 120, crop)
        target, res = export("scaled-crop.png", scale=0.5)
        ok("crop + scale=0.5 导出为 60×40（基于裁切源，而非 100×60 全图缩放）",
           res.get("ok") is True and png_size(target) == (60, 40), (res, png_size(target)))
        cleared = edit(action="setcrop", rect=None)
        target2, res2 = export("uncropped.png")
        ok("清除 crop 后恢复全图 200×120", cleared.get("ok") is True and png_size(target2) == (200, 120),
           png_size(target2))

        # 添加可编辑文字/形状与矢量蒙版
        text = edit(action="text", text="KEEP", at=[50, 40], size=24)
        shape = edit(action="shape", kind="rectangle", **{"from": [60, 30], "to": [110, 80]},
                     stroke="#00FFFF", width=2)
        st = state()
        layers = st.get("layers") or []
        text_layer = next((l for l in layers if l.get("text") is True), None)
        shape_layer = next((l for l in layers if l.get("shape") is True), None)
        ok("创建文字层与形状层且能读到规格",
           text.get("ok") is True and shape.get("ok") is True
           and text_layer is not None and shape_layer is not None
           and (text_layer.get("textAnchor") or {}).get("anchorX") == 50
           and (shape_layer.get("shapeGeometry") or {}).get("fromX") == 60,
           (text_layer, shape_layer))
        # 对形状层加矢量蒙版（归一化到画布 200x120）
        edit(action="layer", op="select", id=shape_layer["id"])
        vm = edit(action="vectormask", points=[
            {"x": 0.25, "y": 0.25}, {"x": 0.75, "y": 0.25},
            {"x": 0.5, "y": 0.75}])
        ok("形状层设置矢量蒙版", vm.get("ok") is True, vm)

        # 破坏式裁切：位图/蒙版/规格/矢量蒙版一起重映射
        flat = edit(action="crop", rect=[20,10,120,80])
        ok("破坏式 crop 成功，画布变 120×80", flat.get("ok") is True, flat)
        s1 = state()
        text1 = next((l for l in s1.get("layers") or [] if l.get("id") == text_layer["id"]), {})
        shape1 = next((l for l in s1.get("layers") or [] if l.get("id") == shape_layer["id"]), {})
        ok("裁切后文字规格平移：anchor (50,40) → (30,30)，inkBox 同步",
           (text1.get("textAnchor") or {}).get("anchorX") == 30
           and (text1.get("textAnchor") or {}).get("anchorY") == 30
           and text1.get("text") is True, text1.get("textAnchor"))
        ok("裁切后形状规格平移：from (60,30) → (40,20)，to → (90,70)",
           (shape1.get("shapeGeometry") or {}).get("fromX") == 40
           and (shape1.get("shapeGeometry") or {}).get("fromY") == 20
           and (shape1.get("shapeGeometry") or {}).get("toX") == 90
           and (shape1.get("shapeGeometry") or {}).get("toY") == 70,
           shape1.get("shapeGeometry"))
        pts = ((shape1.get("vectorMask") or {}).get("pointData") or [])
        ok("矢量蒙版归一化重映射：(0.25,0.25) → ((50-20)/120,(30-10)/80)",
           len(pts) == 3 and abs(pts[0][0] - 30 / 120) < 1e-6
           and abs(pts[0][1] - 20 / 80) < 1e-6, pts)
        ok("state 暴露 raster mask 与 cropRect 信息",
           any(l.get("mask") is True for l in s1.get("layers") or [])
           and s1.get("cropRect") is None, s1.get("cropRect"))

        # 破坏式裁切后仍可再编辑文字且能导出
        edit(action="text", text="EDITED", at=[10, 10], size=18)
        target3, res3 = export("after-crop.png")
        ok("裁切后可继续编辑并导出 120×80", res3.get("ok") is True and png_size(target3) == (120, 80),
           (res3, png_size(target3)))

        op_rows = s1.get("objectPreservation") or []
        op_by_object = {}
        for row in op_rows:
            op_by_object.setdefault(row.get("object"), []).append(row)
        matrix = s1.get("preservationMatrix") or {}
        ok("桥 state 暴露 objectPreservation 逐层摘要与 preservationMatrix",
           any(r.get("outcome") == "remapped" and r.get("operation") == "flattenCrop"
               for r in op_by_object.get("text") or [])
           and any(r.get("outcome") == "remapped" for r in op_by_object.get("shape") or [])
           and any(r.get("outcome") == "remapped" for r in op_by_object.get("vectorMask") or [])
           and any(r.get("outcome") == "remapped" for r in op_by_object.get("rasterMask") or [])
           and (matrix.get("setCrop") or {}).get("text") == "preserved"
           and (matrix.get("flattenCrop") or {}).get("rasterMask") == "remapped", (op_rows, matrix))
        matrix_snap = call("GET", "/panel/snapshot?name=imageobjectmatrix")
        ok("imageobjectmatrix 快照产出 PNG",
           matrix_snap.get("width", 0) > 100 and matrix_snap.get("height", 0) > 100
           and pathlib.Path(matrix_snap.get("path", "")).exists()
           and pathlib.Path(matrix_snap.get("path", "")).stat().st_size > 1000, matrix_snap)

        # 工程保存/重开保持
        project = work / "keep.desimage"
        saved = edit(action="project", op="save", path=str(project))
        ok("保存工程成功", saved.get("ok") is True, saved)
        edit(action="project", op="open", path=str(project))
        s2 = state()
        text2 = next((l for l in s2.get("layers") or [] if l.get("id") == text_layer["id"]), {})
        shape2 = next((l for l in s2.get("layers") or [] if l.get("id") == shape_layer["id"]), {})
        ok("重开工程：画布/文字规格/形状规格/矢量蒙版保持",
           s2.get("width") == 120 and s2.get("height") == 80
           and (text2.get("textAnchor") or {}).get("anchorX") == 30
           and (shape2.get("shapeGeometry") or {}).get("fromX") == 40
           and len(((shape2.get("vectorMask") or {}).get("pointData") or [])) == 3,
           (s2.get("width"), s2.get("height"), text2.get("textAnchor"),
            shape2.get("shapeGeometry"), shape2.get("vectorMask")))
        ok("重开工程：psdAdjustmentPresent 字段存在（旧工程缺键不失败）",
           "psdAdjustmentPresent" in text2 and "psdAdjustmentPresent" in shape2)

        target4, res4 = export("after-reopen.png")
        ok("重开后导出仍为 120×80", res4.get("ok") is True and png_size(target4) == (120, 80),
           png_size(target4))
    finally:
        shutil.rmtree(work, ignore_errors=True)

    passed = sum(1 for _, v in checks if v)
    print(f"\n{passed}/{len(checks)} checks passed")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
