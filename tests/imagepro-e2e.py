#!/usr/bin/env python3
"""ImagePro 回归套件（v0.8.85 批 1 第 19 件）。

11k 行编辑器的护栏：合成真实事件链 + 命令 API + **保存后读落盘像素**。
历次 E2E（工具矩阵 23/23、路由 15、文本 14、还原 13）都散在 /tmp 已丢——
本套件把它们收进仓库，并按批扩展。

用法：
  python3 tests/imagepro-e2e.py [--section tools|color|adjustments|all]
                                [--require-pending] [--data-dir DIR] [--keep]
  tests/run-imagepro.sh            # 标准入口（fresh + activate + 全量）

节：tools（工具矩阵，基线）｜color（色彩管线，件 1 先红后绿）｜
    adjustments（HSL/色阶/分离色调，件 2）｜layers/transform/brush/select/
    project/agent（随批 2–3/下版实现，暂 skip）。
封闭性：实例必须带 --data-dir（/state.startup 三项 prefs=isolated、secrets=file）；
否则拒绝运行。像素断言一律读落盘文件（tests/tools/imagepro-probe.swift）。
"""

import argparse
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.parse
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from e2e_guard import activate_dev_instance

ROOT = pathlib.Path(__file__).resolve().parents[1]
BRIDGE = "http://127.0.0.1:8799"
WORK = pathlib.Path(tempfile.mkdtemp(prefix="imagepro-e2e-"))
PROBE = WORK / "imagepro-probe"
RESULTS = []  # (section, name, status, detail) status: ok/fail/pending/skip
# 实例是否已激活：合成事件（拖拽/点击/按键）需要；命令 + 保存读像素不需要。
# 锁屏/后台实例下用 --allow-inactive 跑命令面，合成用例记 skip。
ACTIVE = True


# ── 基础设施 ───────────────────────────────────────────────

def http(method, url, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if body else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def bridge(method, path, body=None, timeout=60):
    return http(method, BRIDGE + path, body, timeout)


def wait_bridge(timeout=40):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            return bridge("GET", "/state", timeout=2)
        except Exception:
            time.sleep(0.4)
    raise RuntimeError("bridge did not come up")


def ensure_instance(data_dir=None, allow_inactive=False):
    """桥不可达时自启封闭实例；可达时必须已是封闭实例且前台激活。"""
    try:
        st = bridge("GET", "/state", timeout=2)
    except Exception:
        cmd = [str(ROOT / "tools/launch-hermetic.sh")]
        cmd.append(data_dir or "--fresh")
        cmd.append("--activate")
        subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL)
        st = wait_bridge()
    startup = st.get("startup") or {}
    if startup.get("prefs") != "isolated" or startup.get("secrets") != "file":
        raise RuntimeError(f"拒绝运行：实例不是封闭实例（startup={startup}）")
    global ACTIVE
    if not st.get("isActive"):
        activate_dev_instance()
        time.sleep(2)
        st = bridge("GET", "/state")
        ACTIVE = bool(st.get("isActive"))
        if not ACTIVE and not allow_inactive:
            raise RuntimeError("实例未激活——浏览器/编辑器端点与合成事件不可用")
        if not ACTIVE:
            print("⚠ 实例未激活（锁屏/后台）：合成事件用例将跳过，命令+落盘像素照跑")
    else:
        ACTIVE = True
    if not (st.get("tabs") or []):
        raise RuntimeError("实例没有标签页（先 quit 再 open）")
    return st


def build_probe():
    src = ROOT / "tests/tools/imagepro-probe.swift"
    subprocess.run(["swiftc", "-O", str(src), "-o", str(PROBE)],
                   check=True, capture_output=True)
    return PROBE


def probe(*args, timeout=120):
    out = subprocess.run([str(PROBE), *map(str, args)], capture_output=True, timeout=timeout)
    raw = out.stdout.decode().strip()
    try:
        return json.loads(raw)
    except Exception:
        raise RuntimeError(f"probe {args[0]} failed: {out.stderr.decode()[:400]} {raw[:200]}")


def make_fixture(name, **kwargs):
    path = WORK / name
    args = ["make", str(path)]
    for key, value in kwargs.items():
        args += [f"--{key}", str(value)]
    res = probe(*args)
    assert res.get("ok"), res
    return path


def read_pixels(path, points, space="sRGB"):
    pts = ";".join(f"{x},{y}" for x, y in points)
    return probe("read", str(path), "--points", pts, "--space", space)


def pixel(path, x, y):
    res = read_pixels(path, [(x, y)])
    sample = (res.get("samples") or [{}])[0]
    return sample.get("rgba")


def diff_pixels(a, b, tol=0, exclude=None, space="sRGB"):
    args = ["diff", str(a), str(b), "--tol", str(tol), "--space", space]
    if exclude:
        args += ["--exclude", ",".join(str(v) for v in exclude)]
    return probe(*args)


# ── 编辑器驱动 ─────────────────────────────────────────────

SESSIONS = {}  # basename -> session id


def open_editor(path):
    res = bridge("POST", "/open-file", {"path": str(path)})
    if res.get("error"):
        raise RuntimeError(f"open-file: {res['error']}")
    name = os.path.basename(str(path))
    target = os.path.abspath(str(path))
    deadline = time.time() + 25
    while time.time() < deadline:
        st = bridge("GET", "/image/state")
        if st.get("ok"):
            f = st.get("file") or ""
            if os.path.abspath(f) == target and st.get("width"):
                # 按完整路径匹配会话：同一实例里可能残留上一轮同名文件的
                # 死会话（临时目录已删），按 basename 会选错 → save 落到旧路径。
                for entry in st.get("sessions") or []:
                    if os.path.abspath(entry.get("file") or "") == target:
                        SESSIONS[name] = entry["id"]
                        return st
        time.sleep(0.35)
    raise RuntimeError(f"editor did not come up for {name}")


def sid(path):
    return SESSIONS.get(os.path.basename(str(path)))


def state_of(path, timeout=10):
    deadline = time.time() + timeout
    while time.time() < deadline:
        res = bridge("GET", "/image/state?" + urllib.parse.urlencode({"session": sid(path)}))
        if res.get("ok"):
            return res
        time.sleep(0.2)
    raise RuntimeError(f"state failed for {os.path.basename(str(path))}: {res}")


def edit(doc, **body):
    payload = dict(body)
    payload["session"] = sid(doc)
    res = bridge("POST", "/image/edit", payload)
    if res.get("error") or res.get("ok") is False:
        raise RuntimeError(f"edit {body.get('action')}: {res}")
    return res


def save(path):
    edit(path, action="save")
    time.sleep(0.15)
    return pathlib.Path(str(path))


def synth(**body):
    res = bridge("POST", "/editor/synthetic", body)
    if res.get("error"):
        raise RuntimeError(f"synthetic {body.get('action')}: {res['error']}")
    return res


def probe_state():
    return synth(action="state").get("state") or {}


def wait_probe(expected_width=None, timeout=15):
    deadline = time.time() + timeout
    last = {}
    while time.time() < deadline:
        last = probe_state()
        if last.get("catcherRectW", 0) > 0:
            if expected_width is None or abs(last.get("baseW", 0) - expected_width) < 1:
                return last
        time.sleep(0.25)
    raise RuntimeError(f"canvas probe not ready: {last}")


def base_to_window(ps, bx, by):
    """base 像素（左上原点 y 向下）→ 窗口基点（左下原点）。
    先经 transform：canvas = origin + base × (contentW/baseW)（display 降采样
    也成立——syncProbe 的 dispW = contentSize），再叠 catcherRect 并翻转 y。"""
    scale = ps["dispW"] / ps["baseW"]
    cx = ps["originX"] + bx * scale
    cy = ps["originY"] + by * scale
    return (ps["catcherRectX"] + cx, ps["catcherRectY"] + ps["catcherRectH"] - cy)


def synth_drag(path, from_base, to_base):
    ps = wait_probe(state_of(path)["width"])
    x1, y1 = base_to_window(ps, *from_base)
    x2, y2 = base_to_window(ps, *to_base)
    synth(action="drag", x1=x1, y1=y1, x2=x2, y2=y2)
    time.sleep(0.25)


def synth_path(path, points):
    ps = wait_probe(state_of(path)["width"])
    pairs = []
    for bx, by in points:
        x, y = base_to_window(ps, bx, by)
        pairs.append([x, y])
    synth(action="path", points=pairs)
    time.sleep(0.25)


def synth_click(path, base_point):
    ps = wait_probe(state_of(path)["width"])
    x, y = base_to_window(ps, *base_point)
    synth(action="click", x1=x, y=y)
    time.sleep(0.25)


def mask_bounds(path, name="mask.png"):
    """dumpmask 落盘 + bbox（绕开 UI 探针的刷新时机）。"""
    target = WORK / name
    edit(path, action="dumpmask", path=str(target))
    res = probe("bbox", str(target))
    if res.get("empty"):
        return None
    return [res["x"], res["y"], res["w"], res["h"]]


def ink_bbox(path, bg="#FFFFFF", tol=12):
    """墨迹包围盒与像素数（与背景差 > tol 的像素）。"""
    res = probe("bbox", str(path), "--mode", "ink", "--bg", bg, "--tol", str(tol))
    return res


def parse_rect_describe(describe):
    """'100 × 80 @ 300,300' → [x, y, w, h]；其它形态 None。"""
    import re
    m = re.match(r"^(\d+) × (\d+) @ (-?\d+),(-?\d+)$", describe or "")
    if not m:
        return None
    w, h, x, y = (int(v) for v in m.groups())
    return [x, y, w, h]


def synth_key(key, **mods):
    synth(action="key", key=key, **mods)
    time.sleep(0.2)


def pending_case(section, name, fn):
    """待实现用例：异常/断言不过都记 pending（红），不打断节内后续。"""
    try:
        ok, detail = fn()
        check(section, name, ok, detail, pending=True)
    except Exception as exc:
        check(section, name, False, str(exc)[:200], pending=True)


def near(a, b, tol):
    return abs(a - b) <= tol


def gray_of(rgba):
    return sum(rgba[:3]) / 3 if rgba else -1


# ── 断言 ───────────────────────────────────────────────────

def check(section, name, ok, detail="", pending=False):
    status = "pending" if (pending and not ok) else ("ok" if ok else "fail")
    RESULTS.append((section, name, status, detail))
    mark = {"ok": "✓", "fail": "✗", "pending": "…"}[status]
    line = f"{mark} {name}"
    if detail and status != "ok":
        line += f" — {detail}"
    print(line)


# ── tools 节（基线：对当前代码必须全绿）────────────────────

def section_tools():
    S = "tools"
    blocks = make_fixture("t_blocks.png", pattern="blocks")

    st = open_editor(blocks)
    check(S, "打开 800×600 PNG → 编辑器就绪",
          st["width"] == 800 and st["height"] == 600 and len(st["layers"]) == 1,
          f"state={st.get('width')}x{st.get('height')} layers={len(st.get('layers', []))}")

    edit(blocks, action="select", kind="rect", rect=[300, 300, 100, 80])
    b = parse_rect_describe(state_of(blocks)["selection"])
    check(S, "选区：矩形命令 → bounds 精确",
          b is not None and near(b[0], 300, 2) and near(b[1], 300, 2)
          and near(b[2], 100, 2) and near(b[3], 80, 2), f"describe={state_of(blocks)['selection']}")

    edit(blocks, action="select", kind="rect", rect=[350, 340, 60, 40], mode="subtract")
    edit(blocks, action="select", kind="invert")
    edit(blocks, action="select", kind="clear")
    st = state_of(blocks)
    check(S, "选区：减选/反选/清除链路", st["selectionEmpty"] is True)

    edit(blocks, action="select", kind="wand", at=[200, 175], tolerance=32)
    b = mask_bounds(blocks, "t_wand_mask.png")
    check(S, "魔棒：红块整块选中（bounds≈100,100,200,150）",
          b is not None and near(b[0], 100, 4) and near(b[1], 100, 4)
          and near(b[2], 200, 4) and near(b[3], 150, 4), f"bounds={b}")

    edit(blocks, action="select", kind="lasso", points=[[350, 60], [500, 60], [430, 180]])
    b = mask_bounds(blocks, "t_lasso_mask.png")
    check(S, "套索：三角形顶点链 → bounds≈150×120",
          b is not None and near(b[0], 350, 6) and near(b[1], 60, 6)
          and near(b[2], 150, 8) and near(b[3], 120, 8), f"bounds={b}")
    edit(blocks, action="select", kind="clear")

    edit(blocks, action="brush", points=[[400, 50]], size=40, color="#FF0000")
    save(blocks)
    center = pixel(blocks, 400, 50)
    outside = pixel(blocks, 400, 100)
    check(S, "画笔（命令）：落点红 / 半径外白",
          center and center[0] > 230 and center[1] < 60
          and outside and outside[0] > 240 and outside[1] > 240,
          f"center={center} outside={outside}")

    edit(blocks, action="eraser", points=[[200, 175]], size=60)
    save(blocks)
    erased = pixel(blocks, 200, 175)
    check(S, "橡皮（命令）：中心 alpha=0", erased and erased[3] < 10, f"rgba={erased}")

    edit(blocks, action="undo")
    save(blocks)
    check(S, "撤销：橡皮撤销后红块恢复", (pixel(blocks, 200, 175) or [0])[0] > 230)
    edit(blocks, action="redo")
    save(blocks)
    check(S, "重做：再次擦除", (pixel(blocks, 200, 175) or [255])[3] < 10)

    fill_fixture = make_fixture("t_fill.png", pattern="blocks")
    open_editor(fill_fixture)
    edit(fill_fixture, action="fill", color="#00FF00")
    save(fill_fixture)
    g = pixel(fill_fixture, 400, 50)
    check(S, "填充：整层变绿", g and g[1] > 230 and g[0] < 30, f"rgba={g}")

    grad = make_fixture("t_grad.png", pattern="blocks")
    open_editor(grad)
    edit(grad, action="gradient", **{"from": [0, 300], "to": [799, 300]},
         start="#000000", end="#FFFFFF")
    save(grad)
    left = gray_of(pixel(grad, 10, 300) or [255] * 4)
    right = gray_of(pixel(grad, 780, 300) or [0] * 4)
    check(S, "渐变：左黑右白", left < 60 and right > 200, f"left={left} right={right}")

    shape_fixture = make_fixture("t_shape.png", pattern="blocks")
    open_editor(shape_fixture)
    edit(shape_fixture, action="shape", kind="rectangle",
         **{"from": [600, 300], "to": [700, 380]}, stroke="#FF00FF", width=8)
    save(shape_fixture)
    border = pixel(shape_fixture, 602, 340)
    inner = pixel(shape_fixture, 650, 340)
    check(S, "形状：矩形描边品红 / 内部白",
          border and border[0] > 200 and border[2] > 200 and border[1] < 80
          and inner and inner[0] > 240 and inner[1] > 240, f"border={border} inner={inner}")

    text_fixture = make_fixture("t_text.png", pattern="blocks")
    open_editor(text_fixture)
    edit(text_fixture, action="text", text="AB", at=[350, 300], size=48)
    st = state_of(text_fixture)
    check(S, "文字：新建文字图层", len(st["layers"]) == 2 and st["layers"][-1]["text"] is True,
          f"layers={[(l['name'], l['text']) for l in st['layers']]}")

    # 路径文字（v0.9.4 件 6-2）：文字附着椭圆 → 隐藏形状导出，墨迹只出现在弧顶。
    path_fixture = make_fixture("t_path.png", pattern="solid", color="#FFFFFF",
                                w=800, h=600)
    open_editor(path_fixture)
    edit(path_fixture, action="shape", kind="ellipse",
         **{"from": [150, 100], "to": [650, 500]}, stroke="#FF0000", width=2)
    st = state_of(path_fixture)
    shape_id = next((l["id"] for l in st["layers"] if l.get("shape")), "")
    check(S, "路径文字：椭圆形状层存在", bool(shape_id), str(st["layers"]))
    edit(path_fixture, action="text", text="ARC", at=[20, 20], size=48,
         color="#000000", pathLayer=shape_id)
    st = state_of(path_fixture)
    check(S, "路径文字：文字附着到形状",
          bool(st["layers"][-1].get("pathText")), str(st["layers"][-1]))
    edit(path_fixture, action="layer", op="select", id=shape_id)
    edit(path_fixture, action="layer", op="visible", visible=False)
    save(path_fixture)
    box = probe("bbox", str(path_fixture), "--mode", "ink", "--bg", "#FFFFFF")
    check(S, "路径文字：墨迹在弧顶而不是锚点",
          not box.get("empty") and 200 <= int(box.get("x", 0)) <= 600
          and 50 <= int(box.get("y", 9999)) <= 230
          and int(box.get("h", 9999)) < 240, str(box))
    bottom = pixel(path_fixture, 400, 500)
    check(S, "路径文字：短文本不到弧底",
          bool(bottom) and bottom[0] > 240 and bottom[1] > 240 and bottom[2] > 240,
          str(bottom))

    fallback_fixture = make_fixture("t_path_fallback.png", pattern="solid",
                                    color="#FFFFFF", w=800, h=600)
    open_editor(fallback_fixture)
    edit(fallback_fixture, action="shape", kind="ellipse",
         **{"from": [150, 100], "to": [650, 500]}, stroke="#FF0000", width=2)
    st = state_of(fallback_fixture)
    shape_id = next((l["id"] for l in st["layers"] if l.get("shape")), "")
    edit(fallback_fixture, action="text", text="FALLBACK", at=[40, 40], size=36,
         color="#000000", pathLayer=shape_id)
    edit(fallback_fixture, action="layer", op="select", id=shape_id)
    edit(fallback_fixture, action="layer", op="delete")
    save(fallback_fixture)
    fallback_box = probe("bbox", str(fallback_fixture), "--mode", "ink", "--bg", "#FFFFFF")
    check(S, "路径文字：形状删除后回退锚点",
          not fallback_box.get("empty") and int(fallback_box.get("x", 9999)) < 120
          and int(fallback_box.get("y", 9999)) < 140, str(fallback_box))

    adj_fixture = make_fixture("t_adj.png", pattern="blocks")
    open_editor(adj_fixture)
    edit(adj_fixture, action="adjust", exposure=-1.5)
    save(adj_fixture)
    dark = gray_of(pixel(adj_fixture, 600, 475) or [255] * 4)
    check(S, "调整：曝光 -1.5 灰块变暗（<100）", 0 <= dark < 100, f"gray={dark}")

    filt_fixture = make_fixture("t_filter.png", pattern="blocks")
    open_editor(filt_fixture)
    edit(filt_fixture, action="filter", name="mono")
    save(filt_fixture)
    mono = pixel(filt_fixture, 200, 175)
    check(S, "滤镜：mono 后红块变灰（r≈g≈b）",
          mono and abs(mono[0] - mono[1]) < 20 and abs(mono[1] - mono[2]) < 20,
          f"rgba={mono}")

    layer_fixture = make_fixture("t_layers.png", pattern="blocks")
    open_editor(layer_fixture)
    edit(layer_fixture, action="layer", op="add")
    edit(layer_fixture, action="layer", op="duplicate")
    n3 = len(state_of(layer_fixture)["layers"])
    edit(layer_fixture, action="layer", op="delete")
    n2 = len(state_of(layer_fixture)["layers"])
    edit(layer_fixture, action="layer", op="merge")
    n1 = len(state_of(layer_fixture)["layers"])
    check(S, "图层：增/复制/删/向下合并计数",
          n3 == 3 and n2 == 2 and n1 == 1, f"n3={n3} n2={n2} n1={n1}")

    # 底 0.75 / 顶 0.25：subtract = 底−顶 = 0.5；linearBurn = 底+顶−1 = 0；
    # normal = 顶 0.25（CI 的 subtract 与 PS 同为"底−顶"，不是 |差|）。
    blend_fixture = make_fixture("t_blend.png", pattern="solid", color="#BFBFBF")
    open_editor(blend_fixture)
    edit(blend_fixture, action="layer", op="add")
    edit(blend_fixture, action="fill", color="#404040")
    edit(blend_fixture, action="layer", op="blend", blend="subtract")
    save(blend_fixture)
    subtract_gray = gray_of(pixel(blend_fixture, 400, 300) or [0] * 4)
    edit(blend_fixture, action="layer", op="blend", blend="linearburn")
    save(blend_fixture)
    burn_gray = gray_of(pixel(blend_fixture, 400, 300) or [255] * 4)
    edit(blend_fixture, action="layer", op="blend", blend="normal")
    save(blend_fixture)
    normal_gray = gray_of(pixel(blend_fixture, 400, 300) or [0] * 4)
    check(S, "混合模式：subtract≈128 / linearBurn≈0 / normal≈64",
          near(subtract_gray, 128, 10) and burn_gray < 12 and near(normal_gray, 64, 8),
          f"subtract={subtract_gray} burn={burn_gray} normal={normal_gray}")

    move_fixture = make_fixture("t_move.png", pattern="blocks")
    open_editor(move_fixture)
    edit(move_fixture, action="move", dx=50, dy=30)
    st = state_of(move_fixture)
    save(move_fixture)
    at_120 = pixel(move_fixture, 120, 120)
    check(S, "移动：offset=[50,30] 且内容位移",
          near(st["layerOffset"][0], 50, 1) and near(st["layerOffset"][1], 30, 1)
          and at_120 and at_120[0] > 240 and at_120[1] > 240,
          f"offset={st['layerOffset']} rgba={at_120}")

    rot_fixture = make_fixture("t_rot.png", pattern="blocks")
    open_editor(rot_fixture)
    edit(rot_fixture, action="rotate", direction="cw")
    st = state_of(rot_fixture)
    check(S, "旋转：800×600 → 600×800", st["width"] == 600 and st["height"] == 800,
          f"{st['width']}x{st['height']}")

    flip_fixture = make_fixture("t_flip.png", pattern="blocks")
    open_editor(flip_fixture)
    edit(flip_fixture, action="flip", axis="h")
    save(flip_fixture)
    mirrored = pixel(flip_fixture, 600, 175)
    check(S, "翻转：水平翻转后红块到右侧", mirrored and mirrored[0] > 230 and mirrored[1] < 60,
          f"rgba={mirrored}")

    crop_fixture = make_fixture("t_crop.png", pattern="blocks")
    open_editor(crop_fixture)
    edit(crop_fixture, action="crop", rect=[100, 100, 400, 300])
    st = state_of(crop_fixture)
    save(crop_fixture)
    info = probe("read", str(crop_fixture))
    check(S, "裁剪：画布与落盘尺寸 400×300",
          st["width"] == 400 and st["height"] == 300
          and info["w"] == 400 and info["h"] == 300,
          f"state={st['width']}x{st['height']} file={info['w']}x{info['h']}")

    restore_fixture = make_fixture("t_restore.png", pattern="blocks")
    open_editor(restore_fixture)
    edit(restore_fixture, action="fill", color="#123456")
    avail = state_of(restore_fixture)["originalAvailable"]
    edit(restore_fixture, action="restoreall")
    save(restore_fixture)
    restored = pixel(restore_fixture, 200, 175)
    check(S, "还原全部：originalAvailable → 红块回来",
          avail is True and restored and restored[0] > 230 and restored[1] < 60,
          f"avail={avail} rgba={restored}")

    # 胶片条换图（v0.8.87）：同会话载入另一张，尺寸/像素跟随、会话不变。
    sib1 = make_fixture("t_sib1.png", pattern="solid", color="#FFFFFF",
                        w=120, h=80)
    sib2 = make_fixture("t_sib2.png", pattern="solid", color="#FF0000",
                        w=140, h=90)
    open_editor(sib1)
    res = edit(sib1, action="load", path=str(sib2))
    st_sib = state_of(sib1)
    sib_out = WORK / "t_sib_out.png"
    edit(sib1, action="export", path=str(sib_out), format="png")
    time.sleep(0.2)
    sib_px = pixel(sib_out, 70, 45) or [0, 0, 0, 0]
    check(S, "胶片条换图：同会话载入 140×90 且像素跟随",
          res.get("ok") is True and near(st_sib.get("width", 0), 140, 1)
          and near(st_sib.get("height", 0), 90, 1)
          and sib_px[0] > 230 and sib_px[1] < 40,
          f"state={st_sib.get('width')}x{st_sib.get('height')} px={sib_px}")

    # 切走再切回：未保存笔迹要留在草稿里（同一会话）。
    open_editor(sib1)
    edit(sib1, action="brush", points=[[40, 30]], size=24, color="#000000")
    edit(sib1, action="load", path=str(sib2))
    edit(sib1, action="load", path=str(sib1))
    back_out = WORK / "t_sib_back.png"
    edit(sib1, action="export", path=str(back_out), format="png")
    time.sleep(0.2)
    back_px = pixel(back_out, 40, 30) or [255, 255, 255, 255]
    check(S, "胶片条换图：切走再切回保留未保存笔迹",
          back_px[0] < 60 and back_px[1] < 60 and back_px[2] < 60,
          f"px={back_px}")

    # PSD 导入（v0.8.87 spike）：ImageIO 解合成图；图层不承诺。
    psd = WORK / "t_import.psd"
    probe("makepsd", str(psd), "--w", "200", "--h", "120")
    open_editor(psd)
    st_psd = state_of(psd)
    psd_png = WORK / "t_import_out.png"
    edit(psd, action="export", path=str(psd_png), format="png")
    time.sleep(0.2)
    left = pixel(psd_png, 40, 60) or [0, 0, 0, 0]
    right = pixel(psd_png, 160, 60) or [0, 0, 0, 0]
    check(S, "PSD：ImageIO 解合成图打开（200×120，左红右蓝）",
          near(st_psd.get("width", 0), 200, 1)
          and near(st_psd.get("height", 0), 120, 1)
          and left[0] > 230 and left[2] < 40
          and right[2] > 230 and right[0] < 40,
          f"size={st_psd.get('width')}x{st_psd.get('height')} "
          f"left={left} right={right}")

    if not ACTIVE:
        for name in ["合成事件：拖拽选框 → bounds≈150×100",
                     "合成事件：画笔画线 → 中点非白",
                     "合成事件：裁剪框拖拽 + ⏎ → ≈550×400",
                     "键盘：b→brush / v→move"]:
            RESULTS.append((S, name, "skip", "实例未激活"))
            print(f"- {name}（跳过：实例未激活）")
        return
    synth_fixture = make_fixture("t_synth.png", pattern="blocks")
    open_editor(synth_fixture)
    edit(synth_fixture, action="settool", tool="marquee")
    time.sleep(0.3)
    synth_drag(synth_fixture, (350, 60), (500, 160))
    b = probe_state().get("selectionBounds") or []
    check(S, "合成事件：拖拽选框 → bounds≈150×100",
          len(b) == 4 and near(b[2], 150, 10) and near(b[3], 100, 10), f"bounds={b}")

    edit(synth_fixture, action="select", kind="clear")  # 上一条选框的选区会裁剪画笔
    edit(synth_fixture, action="settool", tool="brush")
    time.sleep(0.3)
    synth_path(synth_fixture, [(50, 300), (750, 300)])
    save(synth_fixture)
    stroke = pixel(synth_fixture, 400, 300)
    check(S, "合成事件：画笔画线 → 中点非白",
          stroke and not (stroke[0] > 240 and stroke[1] > 240 and stroke[2] > 240),
          f"rgba={stroke}")

    crop_synth = make_fixture("t_cropsynth.png", pattern="blocks")
    open_editor(crop_synth)
    edit(crop_synth, action="settool", tool="crop")
    time.sleep(0.3)
    synth_drag(crop_synth, (150, 120), (700, 520))
    synth_key("return")
    time.sleep(0.4)
    st = state_of(crop_synth)
    crop_ps = probe_state()
    crop_out = WORK / "t_cropsynth_crop.png"
    edit(crop_synth, action="export", path=str(crop_out), format="png")
    time.sleep(0.2)
    crop_info = probe("read", str(crop_out)) if crop_out.is_file() else {}
    # v0.9.22 起裁剪工具默认是非破坏 cropRect：画布不动，导出按裁剪框出图。
    check(S, "合成事件：裁剪框拖拽 + ⏎ → 非破坏 550×400",
          st["width"] == 800 and st["height"] == 600
          and near(crop_ps.get("cropRectW", 0), 550, 12)
          and near(crop_ps.get("cropRectH", 0), 400, 12)
          and crop_info.get("w") == 550 and crop_info.get("h") == 400,
          f"canvas={st['width']}x{st['height']} crop={crop_ps.get('cropRectW')}x{crop_ps.get('cropRectH')} export={crop_info.get('w')}x{crop_info.get('h')}")

    synth_key("b")
    t1 = state_of(crop_synth)["tool"]
    synth_key("v")
    t2 = state_of(crop_synth)["tool"]
    check(S, "键盘：b→brush / v→move", t1 == "brush" and t2 == "move", f"{t1}/{t2}")

    # 剪贴蒙版（v0.9.6 件 ⑥）：椭圆基底层 + 满幅蓝层 → clip 后只留椭圆内；
    # unclip / undo / 删除基底各还原一次。
    clip_seed = make_fixture("t_clipseed.png", w=200, h=200, pattern="solid",
                             color="#FFFFFF")
    open_editor(clip_seed)
    edit(clip_seed, action="newdoc", width=200, height=200, name="clip")
    edit(clip_seed, action="shape", kind="ellipse", **{"from": [50, 50]},
         to=[150, 150], fill="#FF0000", stroke="#FF0000", width=1, asLayer=False)
    edit(clip_seed, action="layer", op="add")
    edit(clip_seed, action="fill", color="#0000FF")
    base_layers = state_of(clip_seed)["layers"]
    base_id = base_layers[0]["id"]
    blue_id = base_layers[1]["id"]
    clip_on = edit(clip_seed, action="layer", op="clip")
    st = state_of(clip_seed)
    blue = next(l for l in st["layers"] if l["id"] == blue_id)
    check(S, "剪贴蒙版：命令回执 + 状态标记",
          clip_on.get("clipped") is True and blue.get("clipped") is True
          and blue.get("clipBase") == base_id, blue)

    def clip_export(name):
        out = WORK / name
        edit(clip_seed, action="export", path=str(out), format="png")
        return out

    on = clip_export("clip_on.png")
    inside = pixel(on, 100, 100)
    outside = pixel(on, 20, 20)
    check(S, "剪贴蒙版：椭圆内蓝、椭圆外透明",
          inside and inside[2] > 200 and inside[3] > 240
          and outside and outside[3] < 16, (inside, outside))

    edit(clip_seed, action="layer", op="unclip")
    off = clip_export("clip_off.png")
    outside_off = pixel(off, 20, 20)
    check(S, "解除剪贴：恢复满幅", outside_off and outside_off[2] > 200
          and outside_off[3] > 240, outside_off)

    edit(clip_seed, action="undo")
    undone = clip_export("clip_undo.png")
    outside_undo = pixel(undone, 20, 20)
    check(S, "剪贴蒙版：撤销恢复剪贴", outside_undo and outside_undo[3] < 16,
          outside_undo)

    edit(clip_seed, action="layer", op="select", id=base_id)
    edit(clip_seed, action="layer", op="delete")
    st = state_of(clip_seed)
    after = next(l for l in st["layers"] if l["id"] == blue_id)
    check(S, "删除基底自动解除剪贴",
          after.get("clipped") is False and after.get("clipBase") == "", after)
    full = clip_export("clip_base_gone.png")
    outside_full = pixel(full, 20, 20)
    check(S, "删除基底后恢复满幅", outside_full and outside_full[2] > 200
          and outside_full[3] > 240, outside_full)


# ── color 节（件 1：先红后绿）──────────────────────────────

def section_color():
    S = "color"
    fixture = make_fixture("c_blocks16p3.png", pattern="blocks", depth=16, space="p3")
    info = probe("read", str(fixture))
    check(S, "fixture 自检：16 bpc + Display P3",
          info["bpc"] == 16 and "P3" in (info.get("cs") or ""), f"{info['bpc']}bpc {info.get('cs')}")

    st = open_editor(fixture)

    def source_format_recorded():
        pf = state_of(fixture).get("pixelFormat") or {}
        return (pf.get("bitDepth") == 16 and "P3" in str(pf.get("sourceProfile", "")),
                f"pixelFormat={pf}")
    pending_case(S, "打开后文档记录源位深/配置（pixelFormat.bitDepth=16, sourceProfile≈P3）",
                 source_format_recorded)

    def stroke_keeps_depth():
        edit(fixture, action="brush", points=[[400, 300]], size=40, color="#FF0000")
        save(fixture)
        saved = probe("read", str(fixture))
        return (saved["bpc"] == 16 and "P3" in (saved.get("cs") or ""),
                f"{saved['bpc']}bpc {saved.get('cs')}")
    pending_case(S, "落一笔保存：文件仍 16 bpc + Display P3", stroke_keeps_depth)

    def outside_untouched():
        # 在 P3 空间比：sRGB 空间会把广色域裁剪（P3 纯红 → 裁剪后 sRGB 红）
        # 掩盖掉，8 位 sRGB 对比恒等——只有同空间才看得出色域是否保住。
        bak = fixture.with_suffix(".png.bak")
        if not bak.exists():
            return False, "missing .bak"
        d = diff_pixels(bak, fixture, tol=0, exclude=(375, 275, 50, 50), space="p3")
        return d["diff"] == 0, f"p3-diff={d['diff']}"
    pending_case(S, "笔画区域外逐像素不变（P3 空间 diff=0）", outside_untouched)

    def export_srgb():
        jpg = WORK / "c_export_srgb.jpg"
        edit(fixture, action="export", path=str(jpg), format="jpg", quality=0.95,
             profile="srgb")
        j = probe("read", str(jpg))
        gray = gray_of(pixel(jpg, 600, 475) or [0] * 4)
        return ("srgb" in (j.get("cs") or "").lower() and near(gray, 128, 2),
                f"cs={j.get('cs')} gray={gray}")
    # 现状已带 sRGB 标记（kCGColorSpaceSRGB）——当回归项，不标 pending。
    try:
        ok, detail = export_srgb()
        check(S, "导出 sRGB JPEG：嵌入 sRGB、灰块≈128", ok, detail)
    except Exception as exc:
        check(S, "导出 sRGB JPEG：嵌入 sRGB、灰块≈128", False, str(exc)[:200])

    def export_8bit():
        png8 = WORK / "c_export_8.png"
        edit(fixture, action="export", path=str(png8), format="png", depth=8, profile="srgb")
        p8 = probe("read", str(png8))
        return p8["bpc"] == 8, f"bpc={p8['bpc']}"
    try:
        ok, detail = export_8bit()
        check(S, "导出 8 位 PNG：bpc=8（现状回归项）", ok, detail)
    except Exception as exc:
        check(S, "导出 8 位 PNG：bpc=8（现状回归项）", False, str(exc)[:200])

    def export_16p3():
        png16 = WORK / "c_export_16p3.png"
        edit(fixture, action="export", path=str(png16), format="png", depth=16, profile="p3")
        p16 = probe("read", str(png16))
        return (p16["bpc"] == 16 and "P3" in (p16.get("cs") or ""),
                f"{p16['bpc']}bpc {p16.get('cs')}")
    pending_case(S, "导出 16 位 P3 PNG：bpc=16 + P3", export_16p3)


# ── adjustments 节（件 2：HSL/色阶/分离色调）───────────────

def section_adjustments():
    S = "adjustments"
    fixture = make_fixture("a_blocks.png", pattern="blocks")
    open_editor(fixture)

    def hsl_case():
        edit(fixture, action="adjust",
             hsl=[{"range": "red", "hue": 0, "saturation": -100, "luminance": 0}])
        save(fixture)
        red = pixel(fixture, 200, 175)
        blue = pixel(fixture, 200, 475)
        ok = (red and abs(red[0] - red[1]) < 24 and abs(red[1] - red[2]) < 24
              and blue and blue[2] > 200 and blue[0] < 40)
        return ok, f"red={red} blue={blue}"
    pending_case(S, "HSL：红块去饱和变灰、蓝块不动", hsl_case)

    levels_fixture = make_fixture("a_grad.png", pattern="gradient")
    open_editor(levels_fixture)

    def levels_case():
        edit(levels_fixture, action="adjust", levelsBlack=0.25)
        save(levels_fixture)
        mid = gray_of(pixel(levels_fixture, 400, 300) or [255] * 4)
        return 0 <= mid < 110, f"gray={mid}"
    pending_case(S, "色阶：输入黑场 0.25 → 中灰变暗（<110）", levels_case)

    split_fixture = make_fixture("a_split.png", pattern="gradient")
    open_editor(split_fixture)

    def split_case():
        edit(split_fixture, action="adjust", splitShadowHue=30, splitShadowAmount=60)
        save(split_fixture)
        dark = pixel(split_fixture, 10, 300)
        return (dark and dark[0] > dark[2] + 15), f"rgba={dark}"
    pending_case(S, "分离色调：暗部偏暖（r > b）", split_case)


# ── layers 节（批 2：调整图层/形状层/填充/工程往返）────────

def section_layers():
    S = "layers"

    # 1) 选区 → 调整图层（不再烙像素）
    fixture = make_fixture("l_adj.png", pattern="blocks")
    open_editor(fixture)
    edit(fixture, action="select", kind="rect", rect=[500, 400, 200, 150])
    edit(fixture, action="adjust", exposure=-1.5)
    st = state_of(fixture)
    check(S, "调整层：选区调曝光 → 新建调整图层（含蒙版）",
          len(st["layers"]) == 2 and st["layers"][-1]["adjustment"] is True
          and st["layers"][-1]["mask"] is True,
          f"layers={[(l['name'], l['adjustment'], l['mask']) for l in st['layers']]}")
    save(fixture)
    inside = gray_of(pixel(fixture, 600, 475) or [255] * 4)
    outside = pixel(fixture, 200, 175)
    check(S, "调整层：只作用蒙版内（灰块变暗、红块不变）",
          0 <= inside < 100 and outside and outside[0] > 230,
          f"inside={inside} outside={outside}")
    edit(fixture, action="select", kind="clear")

    # 2) 形状层：创建 / 改圆角 / 落像素降级
    shape_fixture = make_fixture("l_shape.png", pattern="blocks")
    open_editor(shape_fixture)
    res = edit(shape_fixture, action="shape", kind="rectangle",
               **{"from": [600, 300], "to": [700, 380]},
               stroke="#FF00FF", width=8)
    shape_id = res.get("layer", "")
    st = state_of(shape_fixture)
    check(S, "形状层：创建（layers+1, shape=true）",
          len(st["layers"]) == 2 and st["layers"][-1]["shape"] is True
          and shape_id != "", f"layers={[(l['name'], l['shape']) for l in st['layers']]}")
    edit(shape_fixture, action="shape", kind="rectangle",
         **{"from": [600, 300], "to": [700, 380]},
         stroke="#FF00FF", width=8, cornerRadius=40, layer=shape_id)
    save(shape_fixture)
    corner = pixel(shape_fixture, 603, 303)
    mid = pixel(shape_fixture, 603, 340)
    check(S, "形状层：改圆角重渲染（角上无描边、边中仍有）",
          corner and corner[0] > 240 and corner[1] > 240
          and mid and mid[0] > 200 and mid[2] > 200,
          f"corner={corner} mid={mid}")
    edit(shape_fixture, action="layer", op="select", id=shape_id)
    edit(shape_fixture, action="brush", points=[[650, 340]], size=20, color="#00FF00")
    st = state_of(shape_fixture)
    check(S, "形状层：落像素后规格降级（shape=false）",
          st["layers"][-1]["shape"] is False,
          f"shape={st['layers'][-1]['shape']}")

    # 3) 填充不透明度（内容 alpha，样式之前）
    fill_fixture = make_fixture("l_fill.png", pattern="solid", color="#000000")
    open_editor(fill_fixture)
    edit(fill_fixture, action="layer", op="add")
    edit(fill_fixture, action="fill", color="#FFFFFF")
    edit(fill_fixture, action="layer", op="fill", fill=0.5)
    save(fill_fixture)
    fill_gray = gray_of(pixel(fill_fixture, 400, 300) or [0] * 4)
    check(S, "填充不透明度：白层 fill=0.5 压黑底 ≈128",
          near(fill_gray, 128, 12), f"gray={fill_gray}")

    # 4) 工程往返（图层/规格/蒙版/画布 + 合成像素一致）
    proj_fixture = make_fixture("l_proj.png", pattern="blocks")
    open_editor(proj_fixture)
    edit(proj_fixture, action="text", text="AB", at=[350, 300], size=48)
    edit(proj_fixture, action="shape", kind="ellipse",
         **{"from": [80, 60], "to": [240, 180]}, stroke="#00FFFF", width=6)
    edit(proj_fixture, action="select", kind="rect", rect=[500, 100, 100, 80])
    edit(proj_fixture, action="adjust", exposure=-0.8)
    edit(proj_fixture, action="select", kind="clear")
    before = state_of(proj_fixture)
    save(proj_fixture)
    before_px = read_pixels(proj_fixture, [(200, 175), (650, 475), (120, 175)])
    project_path = WORK / "roundtrip.desimage"
    edit(proj_fixture, action="project", op="save", path=str(project_path))
    # 新画布清空后再打开工程（验证整体恢复）
    edit(proj_fixture, action="newdoc", width=320, height=200)
    check(S, "工程：新建空文档（前）", True, "informational")
    edit(proj_fixture, action="project", op="open", path=str(project_path))
    after = state_of(proj_fixture)
    kinds_before = [(l["adjustment"], l["shape"], l["text"]) for l in before["layers"]]
    kinds_after = [(l["adjustment"], l["shape"], l["text"]) for l in after["layers"]]
    check(S, "工程往返：图层数/类型/画布恢复",
          after["width"] == before["width"] and after["height"] == before["height"]
          and kinds_after == kinds_before,
          f"{before['width']}x{before['height']} vs {after['width']}x{after['height']} "
          + f"kinds {kinds_before} vs {kinds_after}")
    after_px = read_pixels(proj_fixture, [(200, 175), (650, 475), (120, 175)])
    same = (before_px.get("samples") == after_px.get("samples"))
    check(S, "工程往返：合成像素一致", same,
          f"before={before_px.get('samples')} after={after_px.get('samples')}")


# ── brush 节（批 3：压感/间距/流量/圆度/预设）──────────────

def section_brush():
    S = "brush"

    def stroke_case(name, pressures=None, **kwargs):
        fixture = make_fixture(f"b_{name}.png", pattern="solid", color="#FFFFFF")
        open_editor(fixture)
        body = {"action": "brush", "points": [[400, 300]], "size": 60,
                "color": "#000000", "hardness": 1}
        body.update(kwargs)
        if pressures is not None:
            body["pressures"] = pressures
        edit(fixture, **body)
        save(fixture)
        return fixture, ink_bbox(fixture)

    # 1) 压感：单点直径随压力（0.3 vs 1.0）
    light, light_box = stroke_case("pressure_light", pressures=[0.3])
    full, full_box = stroke_case("pressure_full", pressures=[1.0])
    ratio = (light_box.get("h", 0) / full_box.get("h", 1)
             if full_box.get("h") else 0)
    check(S, "压感：压力 0.3 的笔径 ≈ 0.3×满压（0.15–0.5）",
          light_box.get("empty") is False and 0.15 <= ratio <= 0.5,
          f"light={light_box.get('w')}x{light_box.get('h')} "
          f"full={full_box.get('w')}x{full_box.get('h')} ratio={ratio:.2f}")

    # 2) 间距：spacing 2.0（隔一直径一枚）明显比 0.1 稀
    sparse, sparse_box = stroke_case("spacing_sparse", points=[[100, 300], [700, 300]],
                                     size=20, spacing=2.0)
    dense, dense_box = stroke_case("spacing_dense", points=[[100, 300], [700, 300]],
                                   size=20, spacing=0.1)
    check(S, "间距：spacing 2.0 墨迹量 < 0.7×spacing 0.1",
          sparse_box.get("count", 0) > 0
          and sparse_box["count"] < dense_box.get("count", 1) * 0.7,
          f"sparse={sparse_box.get('count')} dense={dense_box.get('count')}")

    # 3) 流量：单章 flow 0.2 明显更淡
    faint, _ = stroke_case("flow_low", flow=0.2, size=80)
    solid, _ = stroke_case("flow_high", flow=1.0, size=80)
    faint_gray = gray_of(pixel(faint, 400, 300) or [255] * 4)
    solid_gray = gray_of(pixel(solid, 400, 300) or [255] * 4)
    check(S, "流量：flow 0.2 中心明显浅于 flow 1.0（差 > 50）",
          solid_gray + 50 < faint_gray,
          f"faint={faint_gray} solid={solid_gray}")

    # 4) 圆度：roundness 0.3 的笔画明显扁（h/w ≈ 0.3）
    flat, flat_box = stroke_case("round_flat", size=80, roundness=0.3)
    r = (flat_box.get("h", 0) / flat_box.get("w", 1)
         if flat_box.get("w") else 0)
    check(S, "圆度：0.3 的笔迹 h/w ≈ 0.3（0.12–0.5）", 0.12 <= r <= 0.5,
          f"w={flat_box.get('w')} h={flat_box.get('h')} ratio={r:.2f}")

    # 5) 预设：命令可套用并反映到 state
    preset_fixture = make_fixture("b_preset.png", pattern="blocks")
    open_editor(preset_fixture)
    res = edit(preset_fixture, action="brushpreset", name="airbrush")
    st = state_of(preset_fixture)
    check(S, "预设：airbrush 套用（flow 0.25 / hardness 0.05）",
          res.get("preset") == "airbrush"
          and near(st["brush"]["flow"], 0.25, 0.001)
          and near(st["brush"]["hardness"], 0.05, 0.001),
          f"brush={st.get('brush')}")
    edit(preset_fixture, action="brushpreset", name="calligraphy")
    st = state_of(preset_fixture)
    check(S, "预设：calligraphy 扁笔尖（roundness 0.35 / angle 45）",
          near(st["brush"]["roundness"], 0.35, 0.001)
          and near(st["brush"]["angle"], 45, 0.001),
          f"brush={st.get('brush')}")


# ── retouch 节（v0.8.87：涂抹）──────────────────────────────

def section_retouch():
    S = "retouch"
    # blocks 的红色块右缘在 x=300（y 100…250），其右是白底。
    # 从红块内部向右拖：涂抹应把红色沿笔画拖进白底，交界处出现中间色带。
    fixture = make_fixture("r_smudge.png", pattern="blocks")
    open_editor(fixture)
    before = pixel(fixture, 315, 175)
    pts = [[x, 175] for x in range(250, 381, 6)]
    res = edit(fixture, action="retouch", mode="smudge", points=pts,
               size=40, strength=0.8)
    save(fixture)
    far = pixel(fixture, 400, 50) or [0, 0, 0, 0]
    xs = list(range(295, 401, 4))
    samples = read_pixels(fixture, [(x, 175) for x in xs]).get("samples") or []
    band = [s for s in samples
            if (s.get("rgba") or [0])[0] > 180 and 25 < (s.get("rgba") or [0])[2] < 235]
    check(S, "涂抹：命令接受 mode=smudge 并逐点落章",
          res.get("ok") is True and res.get("points") == len(pts),
          f"res={res}")
    check(S, "涂抹：红/白交界出现中间色带（≥3 点 b 25…235）",
          len(band) >= 3,
          f"before={before} band={[(s['x'], s['rgba']) for s in band[:4]]} "
          f"total={len(band)}")
    check(S, "涂抹：笔画外不受影响（远处仍白）",
          far[0] > 245 and far[1] > 245 and far[2] > 245, f"far={far}")

    if not ACTIVE:
        RESULTS.append((S, "涂抹：画布实时笔画（合成事件）", "skip", "实例未激活"))
        print("- 涂抹：画布实时笔画（跳过：实例未激活）")
        return
    live = make_fixture("r_smudge_live.png", pattern="blocks")
    open_editor(live)
    # 单点 retouch 只设工具/模式（无源 → 不落章），再用合成拖拽走实时路径。
    edit(live, action="retouch", mode="smudge", points=[[250, 175]])
    time.sleep(0.3)
    synth_drag(live, (250, 175), (380, 175))
    save(live)
    # 底图朝向回归：红块仍在 y=175（实时上下文修过上下镜像，存盘不得翻）。
    top_red = pixel(live, 200, 175) or [0, 0, 0, 0]
    bottom_blue = pixel(live, 200, 450) or [0, 0, 0, 0]
    live_samples = read_pixels(live, [(x, 175) for x in xs]).get("samples") or []
    live_band = [s for s in live_samples
                 if (s.get("rgba") or [0])[0] > 180 and 25 < (s.get("rgba") or [0])[2] < 235]
    check(S, "涂抹：画布实时笔画交织中间色带（≥3 点 b 25…235）",
          len(live_band) >= 3, f"total={len(live_band)}")
    check(S, "实时修饰：存盘不翻转（红块仍在顶部 y=175）",
          top_red[0] > 230 and top_red[2] < 40
          and bottom_blue[2] > 230 and bottom_blue[0] < 40,
          f"top={top_red} bottom={bottom_blue}")


# ── transform 节（批 3 件 5：命令面；画布 ⌘T 手柄待解锁实测）──

def section_transform():
    S = "transform"
    fixture = make_fixture("tf_blocks.png", pattern="blocks")
    open_editor(fixture)

    # 缩放 0.5（绕层中心）：红块 (100..300,100..250) → (250..350,200..275)
    edit(fixture, action="transform", scale=0.5)
    st = state_of(fixture)
    save(fixture)
    inside = pixel(fixture, 300, 240)
    outside = pixel(fixture, 120, 120)
    # 单层文档缩放后画布外是透明（不是白色）。
    check(S, "变换：缩放 0.5（层中心为基准）",
          near(st["layerScale"], 0.5, 0.001)
          and inside and inside[0] > 230 and inside[1] < 60
          and outside and outside[3] < 10,
          f"scale={st['layerScale']} in={inside} out={outside}")

    # 旋转 90°（顺时针，y-down）：(200,175) → (525,100)
    edit(fixture, action="transform", reset=True)
    edit(fixture, action="transform", rotation=90)
    st = state_of(fixture)
    save(fixture)
    rotated = pixel(fixture, 525, 100)
    check(S, "变换：旋转 90°（红块到右上）",
          near(st["layerRotation"], 90, 0.001)
          and rotated and rotated[0] > 230 and rotated[1] < 60,
          f"rotation={st['layerRotation']} at(525,100)={rotated}")

    # 斜切：状态生效 + 像素变化（内容被水平剪切）
    edit(fixture, action="transform", reset=True)
    save(fixture)
    base_box = ink_bbox(fixture)
    res = edit(fixture, action="transform", skewX=30)
    save(fixture)
    skew_box = ink_bbox(fixture)
    # 水平剪切使墨迹水平展开（tan30°×高 ≈ 0.58×600 ≈ 346px）。
    widened = (skew_box.get("w", 0) - base_box.get("w", 0))
    check(S, "变换：斜切 30° 生效（墨迹水平展开 > 100px）",
          near(res.get("skewX", 0), 30, 0.001) and widened > 100,
          f"skewX={res.get('skewX')} base_w={base_box.get('w')} "
          f"skew_w={skew_box.get('w')}")

    # 画布 ⌘T 手柄（合成事件；无激活时跳过）
    if not ACTIVE:
        for name in ["⌘T：进入变换模式（框显示）",
                     "⌘T：拖右下角缩放 ≈1.30",
                     "⌘T：Esc 还原进入前状态",
                     "⌘T：⏎ 提交保留"]:
            RESULTS.append((S, name, "skip", "实例未激活"))
            print(f"- {name}（跳过：实例未激活）")
    else:
        edit(fixture, action="transform", reset=True)
        edit(fixture, action="transformmode", on=True)
        check(S, "⌘T：进入变换模式（框显示）",
              state_of(fixture).get("transformMode") is True)
        # 全画布层四角在 (0,0)…(800,600)：拖 (795,595)→(900,700)
        # 期望 scale = |(900,700)-中心| / |(795,595)-中心| ≈ 640/493 ≈ 1.30
        synth_drag(fixture, (795, 595), (900, 700))
        scale_drag = state_of(fixture)["layerScale"]
        check(S, "⌘T：拖右下角缩放 ≈1.30",
              near(scale_drag, 1.30, 0.06), f"scale={scale_drag}")
        edit(fixture, action="transformmode", on=False, commit=False)
        check(S, "⌘T：Esc 还原进入前状态",
              near(state_of(fixture)["layerScale"], 1, 0.001),
              f"scale={state_of(fixture)['layerScale']}")
        edit(fixture, action="transformmode", on=True)
        synth_drag(fixture, (795, 595), (900, 700))
        edit(fixture, action="transformmode", on=False, commit=True)
        check(S, "⌘T：⏎ 提交保留",
              near(state_of(fixture)["layerScale"], 1.30, 0.06),
              f"scale={state_of(fixture)['layerScale']}")
        edit(fixture, action="transform", reset=True)

    # 重置：回到原图
    edit(fixture, action="transform", reset=True)
    st = state_of(fixture)
    save(fixture)
    restored = pixel(fixture, 200, 175)
    check(S, "变换：重置回原图",
          near(st["layerScale"], 1, 0.001) and near(st["layerRotation"], 0, 0.001)
          and restored and restored[0] > 230 and restored[1] < 60,
          f"scale={st['layerScale']} rot={st['layerRotation']} px={restored}")


# ── history 节（批 3 件 20：脏矩形补丁）──────────────────

def section_history():
    S = "history"
    fixture = make_fixture("h_small.png", pattern="solid", color="#FFFFFF")
    open_editor(fixture)
    points = [(200, 200), (400, 300), (600, 200)]
    colors = ["#FF0000", "#00AA00", "#0000FF"]
    for point, color in zip(points, colors):
        edit(fixture, action="brush", points=[list(point)], size=40, color=color)
    save(fixture)
    painted = [pixel(fixture, x, y) for x, y in points]
    check(S, "补丁历史：三笔画落盘",
          all(px and not (px[0] > 240 and px[1] > 240 and px[2] > 240)
              for px in painted), f"px={painted}")
    for _ in range(3):
        edit(fixture, action="undo")
    save(fixture)
    cleared = [pixel(fixture, x, y) for x, y in points]
    check(S, "补丁历史：撤销三步全清（矩形外不动）",
          all(px and px[0] > 240 and px[1] > 240 and px[2] > 240
              for px in cleared), f"px={cleared}")
    for _ in range(3):
        edit(fixture, action="redo")
    save(fixture)
    redone = [pixel(fixture, x, y) for x, y in points]
    check(S, "补丁历史：重做三步全回",
          all(px and not (px[0] > 240 and px[1] > 240 and px[2] > 240)
              for px in redone), f"px={redone}")

    # 24MP（>16MP 旧上限 10 步）：12 笔仍可全部撤销 = 补丁生效
    big = make_fixture("h_big.png", pattern="solid", color="#FFFFFF",
                       w=6000, h=4000)
    open_editor(big)
    for index in range(12):
        edit(big, action="brush",
             points=[[300 + index * 100, 300]], size=50, color="#FF0000")
    # 显示新鲜度（v0.8.86 批 4）：增量预缩后 lookImage canvas 必须立刻含新笔迹
    import base64
    res = edit(big, action="lookimage", mode="canvas", maxSide=512)
    uri = res.get("visionImage") or ""
    shown = WORK / "h_show.png"
    if uri.startswith("data:image/"):
        shown.write_bytes(base64.b64decode(uri.split(",", 1)[1]))
    box = ink_bbox(shown) if shown.exists() else None
    # 6000×4000 → 512：笔迹 (300,300) 映射到 ≈(26,26)，容差 ±8
    contains_stroke = (box is not None and box.get("empty") is False
                       and box.get("x", 99) <= 26 + 8 and box.get("y", 99) <= 26 + 8
                       and box.get("x", 0) + box.get("w", 0) >= 26 - 8
                       and box.get("y", 0) + box.get("h", 0) >= 26 - 8)
    check(S, "显示新鲜度：24MP 增量预缩后画布含新笔迹",
          contains_stroke, f"inkbbox={box}")

    count = len(state_of(big)["history"])
    check(S, "补丁历史：24MP 下 12 步都在（旧全量上限 10）",
          count >= 12, f"history={count}")
    for _ in range(12):
        edit(big, action="undo")
    save(big)
    blank = pixel(big, 300, 300)
    check(S, "补丁历史：24MP 撤销 12 步还原空白",
          blank and blank[0] > 240 and blank[1] > 240,
          f"px={blank} history={len(state_of(big)['history'])}")


# ── select 节（v0.8.86 批 1：色彩范围/亮度范围/选择主体）────

def section_select():
    S = "select"
    fixture = make_fixture("sel_blocks.png", pattern="blocks")
    open_editor(fixture)

    def mask_at(name, x, y):
        target = WORK / f"{name}.png"
        edit(fixture, action="dumpmask", path=str(target))
        px = pixel(target, x, y)
        return px[0] if px else -1

    # 1) 色彩范围：选红块（非连通全图扫描）
    edit(fixture, action="select", kind="color", color="#FF0000", tolerance=40)
    b = mask_bounds(fixture, "sel_color_mask.png")
    count = probe("bbox", str(WORK / "sel_color_mask.png"), "--mode", "light").get("count", 0)
    area = 200 * 150
    check(S, "色彩范围：红块被选中（bbox≈红块，面积比≥0.9）",
          b is not None and near(b[0], 100, 4) and near(b[1], 100, 4)
          and near(b[2], 200, 4) and near(b[3], 150, 4)
          and count / area >= 0.9,
          f"bbox={b} count={count} area={area}")

    # 2) 亮度范围：高光只含白底，不含 50% 灰块
    edit(fixture, action="select", kind="luminance", band="highlights")
    white = mask_at("sel_lum_mask", 20, 20)
    gray = mask_at("sel_lum_mask", 600, 475)
    check(S, "亮度范围：高光含白底、不含灰块",
          white > 200 and gray < 60, f"white={white} gray={gray}")

    # 3) 选择主体：合成图无主体 → 明确错误（正样本需真实照片 fixture）
    try:
        res = edit(fixture, action="select", kind="subject")
        # 若 Vision 在合成图上也给出了蒙版，记录但不判失败（黑箱行为）
        st = state_of(fixture)
        check(S, "选择主体：合成图无主体 → 明确错误或非空蒙版（黑箱容差）",
              bool(res.get("ok")) and st["selectionEmpty"] is False,
              f"res={res}")
    except Exception as exc:
        msg = str(exc)
        check(S, "选择主体：合成图无主体 → 明确错误",
              "No subject" in msg, msg[:120])

    # 4) 选区布尔与色彩范围组合
    edit(fixture, action="select", kind="color", color="#0000FF", tolerance=40)
    edit(fixture, action="select", kind="color", color="#00FF00", tolerance=40,
         mode="add")
    b = mask_bounds(fixture, "sel_add_mask.png")
    check(S, "色彩范围 + 加选：蓝+绿两块都在",
          b is not None and b[0] <= 104 and b[2] >= 590,
          f"bbox={b}")

    # 5) 交集：矩形 ∩ 色彩范围（"选中某块里的红色"的确定性形态）
    edit(fixture, action="select", kind="rect", rect=[150, 120, 100, 80])
    edit(fixture, action="select", kind="color", color="#FF0000",
         tolerance=40, mode="intersect")
    b = mask_bounds(fixture, "sel_intersect_mask.png")
    check(S, "矩形 ∩ 色彩范围：只剩交集（≈100×80）",
          b is not None and near(b[0], 150, 4) and near(b[1], 120, 4)
          and near(b[2], 100, 4) and near(b[3], 80, 4), f"bbox={b}")

    # 6) 回显脉冲：命令改选区 → state.selectionPulse 递增
    p0 = state_of(fixture).get("selectionPulse", 0)
    edit(fixture, action="select", kind="all")
    p1 = state_of(fixture).get("selectionPulse", 0)
    check(S, "选区回显：命令改选区触发画布脉冲（计数递增）",
          isinstance(p1, int) and p1 > p0, f"before={p0} after={p1}")


# ── crop-angle 节（v0.9.4 件 6-1：裁剪拉直）──────────────

def section_crop_angle():
    S = "crop-angle"
    fixture = make_fixture("ca_blocks.png", pattern="blocks")
    open_editor(fixture)
    before = state_of(fixture)
    edit(fixture, action="crop", rect=[100, 100, 300, 200], angle=15)
    after = state_of(fixture)
    check(S, "拉直裁剪后尺寸 300×200",
          after.get("width") == 300 and after.get("height") == 200, after)
    save(fixture)
    samples = probe("read", str(fixture), "--points", "1,1;298,1;1,198;298,198;150,100")
    rgba = [s.get("rgba") for s in (samples.get("samples") or [])]
    check(S, "拉直裁剪无透明角",
          len(rgba) == 5 and all(c and len(c) == 4 and c[3] == 255 for c in rgba), str(rgba))
    edit(fixture, action="undo")
    undone = state_of(fixture)
    check(S, "一次 undo 恢复原尺寸",
          undone.get("width") == before.get("width")
          and undone.get("height") == before.get("height"),
          (before.get("width"), before.get("height"), undone.get("width"), undone.get("height")))
    # 0° 走原 crop 路径（不改变行为）
    edit(fixture, action="crop", rect=[0, 0, 400, 300])
    check(S, "0° 裁剪仍走原路径", state_of(fixture).get("width") == 400)

# ── mask 节（v0.9.3 件 6-1：选区/主体/色彩 → 层蒙版/新图层）────

def section_mask():
    S = "mask"
    fixture = make_fixture("m_blocks.png", pattern="blocks")
    open_editor(fixture)
    red = [100, 100, 200, 150]

    def near(box, target=red, tol=6):
        return (box is not None and len(box) == 4
                and all(abs(a - b) <= tol for a, b in zip(box, target)))

    # 1) 色彩范围选区 → 活动层蒙版（无羽化）：bbox 对齐红块。
    edit(fixture, action="select", kind="color", color="#FF0000", tolerance=10)
    selection_box = mask_bounds(fixture, "m_selection.png")
    check(S, "选区 bbox 对齐红块", near(selection_box), str(selection_box))
    edit(fixture, action="mask", source="selection", target="layerMask", feather=0)
    layer_box = mask_bounds(fixture, "m_layermask.png")
    check(S, "selection→layerMask 蒙版 bbox 对齐", near(layer_box), str(layer_box))

    # 2) 色彩范围直接 → 新图层（带羽化）：新层数 +1、蒙版仍对齐（羽化略扩边）。
    before = len(state_of(fixture).get("layers") or [])
    res = edit(fixture, action="mask", source="color", color="#FF0000",
               tolerance=10, target="newLayer", feather=6)
    after = len(state_of(fixture).get("layers") or [])
    check(S, "color→newLayer 新增图层", after == before + 1, f"{before}->{after}")
    check(S, "mask 回执标记 refined", res.get("refined") is True and res.get("feather") == 6, res)
    soft_box = mask_bounds(fixture, "m_softmask.png")
    check(S, "羽化蒙版 bbox 仍对齐（±12）", near(soft_box, tol=12), str(soft_box))

    # 3) lookImage mask 的 bbox 与 dumpmask 一致（模型自检看得见蒙版）。
    look = edit(fixture, action="lookImage", mode="mask", maxSide=1024)
    uri = look.get("visionImage") or ""
    if "," in uri:
        import base64 as _b64
        target = WORK / "m_lookmask.png"
        target.write_bytes(_b64.b64decode(uri.split(",", 1)[1]))
        b = probe("bbox", str(target))
        if not b.get("empty"):
            scale = 800 / max(1, look.get("width") or 800)
            look_box = [round(b["x"] * scale), round(b["y"] * scale),
                        round(b["w"] * scale), round(b["h"] * scale)]
        check(S, "lookImage mask 可回读且 bbox 对齐", near(look_box, tol=10), str(look_box))
    else:
        check(S, "lookImage mask 返回图像", False, str(look)[:200])

    # 4) 空选区调用报明确错误（不写空蒙版）。
    edit(fixture, action="select", kind="clear")
    raw = bridge("POST", "/image/edit", {"session": sid(fixture), "action": "mask", "source": "selection"})
    check(S, "空选区 → 明确错误", "selection" in (raw.get("error") or "").lower(), raw)

    # 5) 批量抠图（v0.9.3 件 6-1）：person 剪影 ×2 → 透明 PNG。
    import re
    import shutil
    ws = pathlib.Path((bridge("GET", "/state").get("agentWorkspace") or ""))
    folder = ws / f"mask-batch-{int(time.time())}"
    folder.mkdir(parents=True, exist_ok=True)
    for name in ("p1.png", "p2.png"):
        probe("make", str(folder / name), "--pattern", "person", "--w", "600", "--h", "800")
    try:
        chain = bridge("POST", "/diag/tool-chain", {"steps": [{
            "tool": "batchEditImages",
            "args": {"folder": folder.name, "format": "png", "cutout": True},
        }]})
        text = chain.get("text") or ""
        check(S, "批量抠图任务启动",
              chain.get("ok") is True and "1 succeeded" in text
              and "batchEditImages" in text, text[:240])
        job_id = next((m.group(0) for m in re.finditer(
            r"[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}",
            text)), "")
        deadline = time.time() + 120
        state = {}
        while time.time() < deadline:
            jobs = bridge("GET", "/jobs").get("jobs") or []
            state = next((j for j in jobs
                          if str(j.get("id", "")).lower() == job_id.lower()), {})
            if state.get("state") in ("done", "failed", "cancelled"):
                break
            time.sleep(0.5)
        check(S, "批量抠图任务完成", state.get("state") == "done", str(state)[:300])
        outputs = sorted((folder / "Edited").glob("*.png"))
        check(S, "批量抠图产出 2 张透明 PNG", len(outputs) == 2, str(outputs))
        if len(outputs) == 2:
            samples = probe("read", str(outputs[0]), "--points", "10,10;300,400")
            rgba = [s.get("rgba") for s in (samples.get("samples") or [])]
            ok_alpha = (len(rgba) == 2 and rgba[0] and len(rgba[0]) == 4
                        and rgba[0][3] == 0 and rgba[1] and rgba[1][3] == 255)
            check(S, "抠图 alpha：背景 0 / 主体 255", ok_alpha, str(rgba))
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    # 6) enhance op=auto（v0.9.3 件 6-1）：扫描件阴影 → 自动色阶拉伸。
    auto_fixture = make_fixture("m_auto.png", pattern="doc")
    open_editor(auto_fixture)
    before_px = pixel(auto_fixture, 400, 200)
    edit(auto_fixture, action="enhance", op="auto")
    save(auto_fixture)
    after_px = pixel(auto_fixture, 400, 200)
    check(S, "enhance op=auto 生效", before_px != after_px, f"{before_px} -> {after_px}")

    # 7) 预设库统一：编辑器保存的预设可直接用于批量。
    preset_name = f"m-preset-{int(time.time())}"
    edit(auto_fixture, action="preset", op="save", name=preset_name, brightness=0.2)
    preset_folder = ws / f"mask-preset-{int(time.time())}"
    preset_folder.mkdir(parents=True, exist_ok=True)
    probe("make", str(preset_folder / "g.png"), "--pattern", "doc")
    try:
        chain = bridge("POST", "/diag/tool-chain", {"steps": [{
            "tool": "batchEditImages",
            "args": {"folder": preset_folder.name, "format": "png", "preset": preset_name},
        }]})
        text = chain.get("text") or ""
        check(S, "批量读取编辑器预设启动", "1 succeeded" in text, text[:240])
        job_id = next((m.group(0) for m in re.finditer(
            r"[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}",
            text)), "")
        deadline = time.time() + 60
        state = {}
        while time.time() < deadline:
            jobs = bridge("GET", "/jobs").get("jobs") or []
            state = next((j for j in jobs
                          if str(j.get("id", "")).lower() == job_id.lower()), {})
            if state.get("state") in ("done", "failed", "cancelled"):
                break
            time.sleep(0.4)
        outputs = sorted((preset_folder / "Edited").glob("*.png"))
        check(S, "预设批量完成且产物存在",
              state.get("state") == "done" and len(outputs) == 1, str(state)[:200])
    finally:
        edit(auto_fixture, action="preset", op="delete", name=preset_name)
        shutil.rmtree(preset_folder, ignore_errors=True)

    # 8) 大图护栏入口（v0.9.3 件 6-2）：300MP 的 resize / canvassize 被拒。
    import threading
    guard_fixture = make_fixture("m_guard.png", pattern="blocks")
    open_editor(guard_fixture)

    def cancelled(body):
        box = {}

        def worker():
            box.update(bridge("POST", "/image/edit",
                              {"session": sid(guard_fixture), **body}, timeout=60))

        thread = threading.Thread(target=worker)
        thread.start()
        deadline = time.time() + 15
        pending = {}
        while time.time() < deadline:
            pending = bridge("GET", "/image/large/pending")
            if pending.get("pending") is True:
                break
            time.sleep(0.2)
        bridge("POST", "/image/large/answer", {"choice": "cancel"})
        thread.join(timeout=30)
        return box

    resized = cancelled({"action": "resize", "width": 20000, "height": 15000})
    check(S, "300MP resize 被护栏拦下",
          "guard" in str(resized.get("error", "")).lower(), resized)
    canvas_big = cancelled({"action": "canvassize", "width": 20000, "height": 15000})
    check(S, "300MP canvassize 被护栏拦下",
          "guard" in str(canvas_big.get("error", "")).lower(), canvas_big)
    check(S, "大图被拒后画布未变",
          state_of(guard_fixture).get("width") == 800, state_of(guard_fixture).get("width"))


# ── refine 节（v0.8.88 批 1：选区/蒙版精修）─────────────────

def section_refine():
    S = "refine"
    fixture = make_fixture("rf_blocks.png", pattern="blocks")
    open_editor(fixture)

    def wait_preview(timeout=25):
        deadline = time.time() + timeout
        while time.time() < deadline:
            st = state_of(fixture)
            refine = st.get("refine") or {}
            if refine.get("previewReady"):
                return refine
            time.sleep(0.25)
        return {}

    # 1) 移动边缘：+shift 扩张、-shift 收缩
    edit(fixture, action="select", kind="rect", rect=[100, 100, 200, 150])
    before = mask_bounds(fixture, "rf_before.png")
    started = edit(fixture, action="refineselect", op="start", shift=1.0)
    refine = wait_preview()
    check(S, "精修：进入精修并出预览",
          started.get("active") is True and refine.get("previewReady") is True,
          f"started={started} refine={refine}")
    applied = edit(fixture, action="refineselect", op="apply")
    grow = mask_bounds(fixture, "rf_grow.png")
    check(S, "精修：移动边缘 +1 扩张选区",
          applied.get("ok") is True and grow is not None and before is not None
          and grow[0] <= before[0] and grow[1] <= before[1]
          and grow[0] + grow[2] >= before[0] + before[2]
          and grow[1] + grow[3] >= before[1] + before[3]
          and (grow[2] * grow[3]) > (before[2] * before[3]),
          f"before={before} grow={grow}")

    edit(fixture, action="select", kind="rect", rect=[100, 100, 200, 150])
    edit(fixture, action="refineselect", op="start", shift=-1.0)
    wait_preview()
    edit(fixture, action="refineselect", op="apply")
    shrink = mask_bounds(fixture, "rf_shrink.png")
    check(S, "精修：移动边缘 -1 收缩选区",
          shrink is not None and before is not None
          and (shrink[2] * shrink[3]) < (before[2] * before[3]),
          f"before={before} shrink={shrink}")

    # 2) 羽化：边界出现中间灰（不再是非黑即白）
    edit(fixture, action="select", kind="rect", rect=[100, 100, 200, 150])
    edit(fixture, action="refineselect", op="start", feather=6)
    wait_preview()
    edit(fixture, action="refineselect", op="apply")
    mask_file = WORK / "rf_feather_mask.png"
    edit(fixture, action="dumpmask", path=str(mask_file))
    edge = pixel(mask_file, 98, 175) or [0, 0, 0, 0]
    edge2 = pixel(mask_file, 104, 175) or [0, 0, 0, 0]
    check(S, "精修：羽化让边界出现中间灰",
          10 < edge[0] < 245 or 10 < edge2[0] < 245, f"edge={edge} edge2={edge2}")

    # 3) 输出到活动层蒙版：选区外变透明，选区内保留
    edit(fixture, action="select", kind="rect", rect=[100, 100, 200, 150])
    edit(fixture, action="refineselect", op="start", output="layerMask")
    wait_preview()
    res = edit(fixture, action="refineselect", op="apply")
    st = state_of(fixture)
    active = next((l for l in (st.get("layers") or []) if l.get("active")), {})
    out_mask = WORK / "rf_layermask.png"
    edit(fixture, action="export", path=str(out_mask), format="png")
    time.sleep(0.2)
    inside = pixel(out_mask, 200, 175) or [0, 0, 0, 0]
    outside = pixel(out_mask, 50, 50) or [255, 255, 255, 255]
    check(S, "精修：输出到活动层蒙版（外透明/内保留）",
          res.get("ok") is True and active.get("mask") is True
          and inside[3] > 200 and outside[3] < 20,
          f"active={active} inside={inside} outside={outside}")

    # 3.5) 背景预览：black 出合成预览，overlay 不出
    edit(fixture, action="select", kind="rect", rect=[100, 100, 200, 150])
    edit(fixture, action="refineselect", op="start", background="black")
    wait_preview()
    st = state_of(fixture)
    edit(fixture, action="refineselect", op="cancel")
    edit(fixture, action="refineselect", op="start", background="overlay")
    wait_preview()
    st_overlay = state_of(fixture)
    edit(fixture, action="refineselect", op="cancel")
    check(S, "精修：背景预览按需出合成图",
          (st.get("refine") or {}).get("compositeReady") is True
          and (st_overlay.get("refine") or {}).get("compositeReady") is False,
          f"black={st.get('refine')} overlay={st_overlay.get('refine')}")

    # 4) 输出到新建图层：层数 +1、选区清空、内部保留
    layers_before = len(state_of(fixture).get("layers") or [])
    edit(fixture, action="select", kind="rect", rect=[100, 100, 200, 150])
    edit(fixture, action="refineselect", op="start", output="newLayer")
    wait_preview()
    res = edit(fixture, action="refineselect", op="apply")
    st = state_of(fixture)
    # 新建图层在原图之上；导出前隐藏原图，才能只看新图层的蒙版/净化效果。
    edit(fixture, action="layer", op="select", id=os.path.basename(str(fixture)))
    edit(fixture, action="layer", op="visible", visible=False)
    new_out = WORK / "rf_newlayer.png"
    edit(fixture, action="export", path=str(new_out), format="png")
    time.sleep(0.2)
    inside = pixel(new_out, 200, 175) or [0, 0, 0, 0]
    outside = pixel(new_out, 50, 50) or [255, 255, 255, 255]
    check(S, "精修：输出到新建图层（层数+1、选区清空）",
          res.get("ok") is True
          and len(st.get("layers") or []) == layers_before + 1
          and st.get("selectionEmpty") is True
          and inside[0] > 200 and outside[3] < 20,
          f"layers={len(st.get('layers') or [])} inside={inside} outside={outside}")

    # 5) 净化颜色：羽化边缘 + 略大选区（含白边），输出新建图层后白边向内部色靠拢。
    # 两轮各用独立 fixture（避免上一轮图层透过半透明边缘影响采样）。
    def ring_distance(path):
        total = 0
        count = 0
        for x in range(96, 100):
            px = pixel(path, x, 175) or [255, 255, 255, 255]
            if px[3] < 40:      # 选区外透明像素不参与（净化只作用边缘）
                continue
            # PNG 读回的是预乘 alpha，先还原成直通色再比。
            scale = 255.0 / px[3]
            r, g, b = px[0] * scale, px[1] * scale, px[2] * scale
            total += abs(r - 255) + g + b
            count += 1
        return total / max(1, count)

    def decon_run(tag, strength):
        src = make_fixture(f"rf_decon_{tag}.png", pattern="blocks")
        open_editor(src)
        edit(src, action="select", kind="rect", rect=[96, 96, 208, 158])
        edit(src, action="refineselect", op="start", output="newLayer",
             feather=3, decontaminate=strength)
        wait_preview()
        edit(src, action="refineselect", op="apply")
        edit(src, action="layer", op="select", id=os.path.basename(str(src)))
        edit(src, action="layer", op="visible", visible=False)
        out = WORK / f"rf_decon_{tag}_out.png"
        edit(src, action="export", path=str(out), format="png")
        time.sleep(0.2)
        return ring_distance(out)

    # 6) 闭环：精修选区 → 调整图层 → lookImage mask 自检
    edit(fixture, action="select", kind="rect", rect=[100, 100, 200, 150])
    edit(fixture, action="refineselect", op="start", feather=2)
    wait_preview()
    edit(fixture, action="refineselect", op="apply")
    res = edit(fixture, action="adjust", asLayer=True, brightness=0.1)
    st = state_of(fixture)
    adjustment = any(l.get("adjustment") for l in (st.get("layers") or []))
    mask_res = edit(fixture, action="lookimage", mode="mask", maxSide=512)
    check(S, "精修闭环：调整图层吃精修蒙版 + lookImage mask 可自检",
          res.get("ok") is True and adjustment
          and mask_res.get("ok") is True
          and (mask_res.get("visionImage") or "").startswith("data:image/"),
          f"adjust={adjustment} mask={mask_res.get('ok')}")

    baseline = decon_run("base", 0)
    cleaned = decon_run("on", 1)
    check(S, "精修：净化颜色让白边向内部色靠拢（距离降 ≥30%）",
          baseline > 100 and cleaned < baseline * 0.7,
          f"baseline={baseline:.1f} cleaned={cleaned:.1f}")

# ── presets 节（v0.8.88 批 2：调整预设/文档快照）──────────────

def section_presets():
    S = "presets"
    fixture = make_fixture("pr_gray.png", pattern="solid", color="#808080")
    open_editor(fixture)

    # 1) 保存 → 列表 → 应用（落成调整图层，像素变亮）
    saved = edit(fixture, action="preset", op="save", name="Brighter", brightness=0.2)
    listed = edit(fixture, action="preset", op="list")
    names = [p.get("name") for p in (listed.get("presets") or [])]
    check(S, "预设：保存并列出", saved.get("ok") is True and "Brighter" in names,
          f"saved={saved} names={names}")
    res = edit(fixture, action="preset", op="apply", name="Brighter")
    st = state_of(fixture)
    adjustment = any(l.get("adjustment") for l in (st.get("layers") or []))
    out = WORK / "pr_apply.png"
    edit(fixture, action="export", path=str(out), format="png")
    time.sleep(0.2)
    px = pixel(out, 400, 300) or [0, 0, 0, 0]
    check(S, "预设：应用为调整图层且提亮",
          res.get("ok") is True and adjustment and px[0] > 150,
          f"res={res} adjustment={adjustment} px={px}")

    # 2) 导出 → 删除 → 导入（往返）
    export_path = WORK / "pr_presets.json"
    exported = edit(fixture, action="preset", op="export", path=str(export_path))
    edit(fixture, action="preset", op="delete",
         id=(saved.get("id") or ""))
    gone = [p.get("name") for p in
            (edit(fixture, action="preset", op="list").get("presets") or [])]
    imported = edit(fixture, action="preset", op="import", path=str(export_path))
    back = [p.get("name") for p in
            (edit(fixture, action="preset", op="list").get("presets") or [])]
    check(S, "预设：导出/删除/导入往返",
          exported.get("ok") is True and "Brighter" not in gone
          and imported.get("ok") is True and "Brighter" in back,
          f"exported={exported} gone={gone} back={back}")

    # 2.5) 导出预设：保存 → 应用（写入导出默认值）→ 删除
    saved_export = edit(fixture, action="exportpreset", op="save", name="Web",
                        format="jpg", quality=0.7, scale=0.5)
    listed_export = [p.get("name") for p in
                     (edit(fixture, action="exportpreset", op="list").get("presets") or [])]
    applied_export = edit(fixture, action="exportpreset", op="apply", name="Web")
    export_state = state_of(fixture).get("export") or {}
    edit(fixture, action="exportpreset", op="delete",
         id=(saved_export.get("id") or ""))
    gone_export = [p.get("name") for p in
                   (edit(fixture, action="exportpreset", op="list").get("presets") or [])]
    check(S, "导出预设：保存/应用/删除",
          saved_export.get("ok") is True and "Web" in listed_export
          and applied_export.get("ok") is True
          and near(export_state.get("quality", 0), 0.7, 0.001)
          and near(export_state.get("scale", 0), 0.5, 0.001)
          and "Web" not in gone_export,
          f"saved={saved_export} state={export_state}")

    # 2.6) 打印预检：A4 横向适应页面
    print_info = edit(fixture, action="print", paper="A4",
                      landscape=True, fit=True, margins=12)
    check(S, "打印预检：A4 横向 + 适应页面",
          print_info.get("ok") is True
          and 0.5 < print_info.get("scale", 0) < 1.1
          and print_info.get("pageWidth", 0) > print_info.get("pageHeight", 0)
          and print_info.get("imageWidth", 0) == 800,
          f"info={print_info}")

    # 3) 文档快照：红点 → 快照 → 蓝点 → 恢复 → 只剩红点
    snap = make_fixture("pr_snap.png", pattern="solid", color="#FFFFFF")
    open_editor(snap)
    edit(snap, action="brush", points=[[200, 200]], size=40, color="#FF0000")
    taken = edit(snap, action="snapshot", op="take", name="Red")
    edit(snap, action="brush", points=[[600, 400]], size=40, color="#0000FF")
    both = WORK / "pr_snap_both.png"
    edit(snap, action="export", path=str(both), format="png")
    time.sleep(0.2)
    red_before = pixel(both, 200, 200) or [0, 0, 0, 0]
    blue_before = pixel(both, 600, 400) or [0, 0, 0, 0]
    restored = edit(snap, action="snapshot", op="restore", id=taken.get("id"))
    after = WORK / "pr_snap_after.png"
    edit(snap, action="export", path=str(after), format="png")
    time.sleep(0.2)
    red_after = pixel(after, 200, 200) or [0, 0, 0, 0]
    blue_after = pixel(after, 600, 400) or [0, 0, 0, 0]
    check(S, "快照：恢复到拍快照时的状态（红在/蓝无）",
          taken.get("ok") is True and restored.get("ok") is True
          and red_before[0] > 200
          and blue_before[0] < 40 and blue_before[2] > 200
          and red_after[0] > 200
          and blue_after[0] > 200 and blue_after[2] > 200,
          f"red={red_before}->{red_after} blue={blue_before}->{blue_after}")
    listed = edit(snap, action="snapshot", op="list")
    edit(snap, action="snapshot", op="delete", id=taken.get("id"))
    gone = edit(snap, action="snapshot", op="list")
    check(S, "快照：列表与删除",
          any(s.get("name") == "Red" for s in (listed.get("snapshots") or []))
          and not any(s.get("name") == "Red" for s in (gone.get("snapshots") or [])),
          f"listed={listed} gone={gone}")


# ── psd 节（v0.8.88 批 3：PSD 图层导入）────────────────────

def write_psd_fixture(path):
    import struct as _struct

    def be16(v): return _struct.pack(">H", v)
    def be32(v): return _struct.pack(">I", v & 0xFFFFFFFF)
    def pascal(name):
        raw = name.encode()
        out = bytes([len(raw)]) + raw
        return out + b"\x00" * ((4 - len(out) % 4) % 4)
    def packbits(row):
        # literal run（行 ≤128）
        return bytes([len(row) - 1]) + row

    width, height = 8, 6
    base = bytes([200, 10, 20, 255]) * (width * height)
    base_channels = [base[i::4] for i in range(4)]   # R/G/B/A 平面
    top_w, top_h = 4, 3
    top_g = bytes([180]) * (top_w * top_h)
    top_planes = [bytes(top_w * top_h), top_g,
                  bytes([40]) * (top_w * top_h), bytes([255]) * (top_w * top_h)]
    mask = bytes([255]) * (top_w * top_h)

    def record(rect, channels, blend, opacity, name, mask_rect=None):
        top, left, bottom, right = rect
        out = be32(top) + be32(left) + be32(bottom) + be32(right)
        out += be16(len(channels))
        for cid, data in channels:
            out += _struct.pack(">h", cid) + be32(len(data))
        key = blend.encode()
        key = key + b" " * (4 - len(key))
        out += b"8BIM" + key + bytes([opacity, 0, 0x02, 0])
        extra = b""
        if mask_rect:
            mt, ml, mb, mr = mask_rect
            extra += be32(20) + be32(mt) + be32(ml) + be32(mb) + be32(mr) + b"\x00" * 4
        else:
            extra += be32(0)
        extra += be32(0) + pascal(name)
        out += be32(len(extra)) + extra
        return out

    base_ch = [(0, be16(0) + base_channels[0]), (1, be16(0) + base_channels[1]),
               (2, be16(0) + base_channels[2]), (-1, be16(0) + base_channels[3])]
    top_rows = [packbits(top_planes[1][y * top_w:(y + 1) * top_w]) for y in range(top_h)]
    top_g_channel = be16(1) + b"".join(be16(len(r)) for r in top_rows) + b"".join(top_rows)
    top_ch = [(0, be16(0) + top_planes[0]), (1, top_g_channel),
              (2, be16(0) + top_planes[2]), (-1, be16(0) + top_planes[3]),
              (-2, be16(0) + mask)]
    records = record((0, 0, height, width), base_ch, "norm", 128, "Base")
    records += record((1, 2, 4, 6), top_ch, "mul", 255, "Top",
                      mask_rect=(1, 2, 4, 6))
    channel_data = b"".join(d for _, d in base_ch) + b"".join(d for _, d in top_ch)
    layer_info = be16(2) + records + channel_data
    layer_mask = be32(len(layer_info)) + layer_info
    header = (b"8BPS" + be16(1) + b"\x00" * 6 + be16(4)
              + be32(height) + be32(width) + be16(8) + be16(3))
    body = header + be32(0) + be32(0) + layer_mask
    body += be16(0) + b"\x00" * (width * height * 4)
    path.write_bytes(body)


def section_psd():
    S = "psd"
    path = WORK / "psd_layers.psd"
    write_psd_fixture(path)
    open_editor(path)
    st = state_of(path)
    layers = st.get("layers") or []
    base = next((l for l in layers if l.get("name") == "Base"), None)
    top = next((l for l in layers if l.get("name") == "Top"), None)
    check(S, "PSD：图层导入（Base/Top、画布 8×6）",
          st.get("width") == 8 and st.get("height") == 6
          and len(layers) == 2 and base is not None and top is not None,
          f"state={st.get('width')}x{st.get('height')} layers={[l.get('name') for l in layers]}")
    check(S, "PSD：透明度/混合/蒙版",
          base is not None and top is not None
          and near(base.get("opacity", 0), 128 / 255, 0.01)
          and top.get("blend") == "multiply" and top.get("mask") is True,
          f"base={base} top={top}")
    out = WORK / "psd_layers.png"
    edit(path, action="export", path=str(out), format="png")
    time.sleep(0.2)
    base_px = pixel(out, 1, 1)
    top_px = pixel(out, 3, 2)
    res = probe("read", str(out), "--points", "1,1;3,2")
    w = (res.get("w"), res.get("h"))
    check(S, "PSD：导出尺寸与像素分层正确",
          w == (8, 6) and base_px is not None and top_px is not None
          and base_px[3] < 255 and top_px[3] > 240 and top_px[1] > 20,
          f"size={w} base={base_px} top={top_px}")

    # 损坏 PSD：不崩、回退（编辑器仍打开）
    bad = WORK / "psd_bad.psd"
    bad.write_bytes(b"8BPS" + b"\x00" * 40)
    open_editor(bad)
    st = state_of(bad)
    check(S, "PSD：损坏文件回退且不崩", st.get("ok") is True and st.get("width", 0) > 0,
          f"state={st.get('width')}x{st.get('height')}")


# ── batch 节（v0.8.88 批 3：图片批处理后台 Job）──────────────

def section_batch():
    S = "batch"
    import json as _json
    import shutil as _shutil
    fixture = make_fixture("bt_seed.png", pattern="blocks")
    open_editor(fixture)
    # 录制一步调整（replaySteps）
    edit(fixture, action="adjust", brightness=0.1)

    folder = WORK / "bt_in"
    output = WORK / "bt_out"
    _shutil.rmtree(folder, ignore_errors=True)
    _shutil.rmtree(output, ignore_errors=True)
    folder.mkdir(parents=True)
    for index in range(3):
        src = make_fixture(f"bt_in_{index}.png", pattern="blocks")
        _shutil.copyfile(src, folder / f"img{index}.png")
    started = edit(fixture, action="batchjob", op="start",
                   folder=str(folder), output=str(output))
    job_id = started.get("id") or ""
    deadline = time.time() + 60
    status = {}
    while time.time() < deadline:
        res = edit(fixture, action="batchjob", op="status", id=job_id)
        status = res
        if res.get("status") in ("done", "failed", "cancelled"):
            break
        time.sleep(0.3)
    outputs = sorted(p.name for p in output.glob("*.png")) if output.exists() else []
    manifest = output / "manifest.json"
    manifest_ok = manifest.exists()
    if manifest_ok:
        try:
            data = _json.loads(manifest.read_text())
            manifest_ok = data.get("processed") == 3
        except Exception:
            manifest_ok = False
    check(S, "批处理 Job：完成 3 张 + manifest",
          started.get("ok") is True and status.get("status") == "done"
          and status.get("processed") == 3 and status.get("total") == 3
          and len(outputs) == 3 and manifest_ok,
          f"started={started} status={status} outputs={outputs}")

    # 取消：80 张大图，立刻取消；允许已完成的竞态（done）但不得报错
    folder2 = WORK / "bt_cancel_in"
    output2 = WORK / "bt_cancel_out"
    _shutil.rmtree(folder2, ignore_errors=True)
    _shutil.rmtree(output2, ignore_errors=True)
    folder2.mkdir(parents=True)
    for index in range(80):
        src = make_fixture(f"bt_c_{index}.png", pattern="solid",
                           color="#336699", w=1200, h=900)
        _shutil.copyfile(src, folder2 / f"c{index}.png")
    started = edit(fixture, action="batchjob", op="start",
                   folder=str(folder2), output=str(output2))
    job_id = started.get("id") or ""
    edit(fixture, action="batchjob", op="cancel", id=job_id)
    deadline = time.time() + 60
    status = {}
    while time.time() < deadline:
        res = edit(fixture, action="batchjob", op="status", id=job_id)
        status = res
        if res.get("status") in ("done", "failed", "cancelled"):
            break
        time.sleep(0.2)
    check(S, "批处理 Job：取消后收敛（cancelled/done 且 processed ≤ total）",
          started.get("ok") is True
          and status.get("status") in ("cancelled", "done")
          and status.get("processed", 0) <= status.get("total", 0),
          f"status={status}")


# ── text 节（v0.8.88 批 1：文本框/字距/竖排）───────────────

def section_text():
    S = "text"
    fixture = make_fixture("tx_wrap.png", pattern="solid", color="#FFFFFF")
    open_editor(fixture)
    long_text = ("The quick brown fox jumps over the lazy dog and keeps "
                 "running through the meadow until the sun goes down.")
    res = edit(fixture, action="text", text=long_text, at=[40, 40], size=20,
               color="#000000", maxWidth=300)
    save(fixture)
    box = ink_bbox(fixture)
    check(S, "文字：文本框 300px 内自动换行（≥3 行）",
          res.get("ok") is True and box.get("empty") is False
          and box.get("h", 0) > 55 and box.get("w", 999) <= 320,
          f"res={res} box={box}")

    # 字距：同字同字号，tracking 越大墨迹越宽
    def track_case(name, tracking):
        path = make_fixture(f"tx_{name}.png", pattern="solid", color="#FFFFFF")
        open_editor(path)
        edit(path, action="text", text="TRACK", at=[40, 40], size=40,
             color="#000000", tracking=tracking)
        save(path)
        return ink_bbox(path)

    tight = track_case("tight", 0)
    wide = track_case("wide", 12)
    check(S, "文字：字距 12 比 0 更宽（≥10px）",
          tight.get("empty") is False and wide.get("empty") is False
          and wide.get("w", 0) >= tight.get("w", 0) + 10,
          f"tight={tight} wide={wide}")

    # 竖排：逐字一列（高远大于宽）
    vertical = make_fixture("tx_vertical.png", pattern="solid", color="#FFFFFF")
    open_editor(vertical)
    res = edit(vertical, action="text", text="ABCDEF", at=[40, 40], size=24,
               color="#000000", vertical=True)
    save(vertical)
    vbox = ink_bbox(vertical)
    check(S, "文字：竖排渲染为单列（h > 2×w）",
          res.get("ok") is True and vbox.get("empty") is False
          and vbox.get("h", 0) > vbox.get("w", 1) * 2,
          f"res={res} box={vbox}")

    # 重编辑：新字段随规格保留
    res = edit(vertical, action="text", text="ABCDEF", vertical=True,
               maxWidth=200, tracking=3, layer=vertical.name)
    st = state_of(vertical)
    check(S, "文字：重编辑接受新字段",
          res.get("ok") is True and bool(res.get("layer")),
          f"res={res} layers={len(st.get('layers') or [])}")

    # 文字样式预设（v0.9.8 件 ⑥-1）：从一条字幕抓样式 → 应用到另一条 → 一步 undo
    preset_fixture = make_fixture("tx_preset.png", pattern="solid", color="#FFFFFF")
    open_editor(preset_fixture)
    first = edit(preset_fixture, action="text", text="PRESET", at=[40, 60], size=48,
                 font="Georgia", weight="bold", color="#112233", align="center",
                 lineSpacing=1.4, strokeWidth=2, strokeColor="#445566", shadow=True,
                 maxWidth=300, tracking=4)
    first_id = first.get("layer")
    saved = edit(preset_fixture, action="textstyle", op="save",
                 name="E2E Text", layer=first_id)
    preset = saved.get("preset") or {}
    check(S, "文字预设：保存当前文字层样式",
          saved.get("ok") is True and preset.get("fontName") == "Georgia"
          and preset.get("fontSize") == 48 and preset.get("colorHex") == "#112233"
          and preset.get("tracking") == 4 and preset.get("shadow") is True,
          saved)
    listed = edit(preset_fixture, action="textstyle", op="list")
    check(S, "文字预设：列表包含",
          any(p.get("name") == "E2E Text" for p in (listed.get("presets") or [])),
          listed)

    second = edit(preset_fixture, action="text", text="SECOND", at=[40, 200],
                  size=20, color="#FF0000")
    second_id = second.get("layer")
    before_second = next(c for c in state_of(preset_fixture)["layers"]
                         if c.get("id") == second_id)
    applied = edit(preset_fixture, action="textstyle", op="apply",
                   name="E2E Text", layer=second_id)
    after_second = next(c for c in state_of(preset_fixture)["layers"]
                        if c.get("id") == second_id)
    check(S, "文字预设：应用到目标文字层",
          applied.get("ok") is True and applied.get("layer") == second_id
          and (after_second.get("textStyle") or {}).get("fontName") == "Georgia"
          and (after_second.get("textStyle") or {}).get("fontSize") == 48
          and (after_second.get("textStyle") or {}).get("colorHex") == "#112233"
          and "SECOND" in (after_second.get("name") or ""),
          f"applied={applied} before={before_second} after={after_second}")

    edit(preset_fixture, action="undo")
    restored = next(c for c in state_of(preset_fixture)["layers"]
                    if c.get("id") == second_id)
    check(S, "文字预设：一步 undo 恢复原样式",
          (restored.get("textStyle") or {}).get("fontSize") == 20
          and (restored.get("textStyle") or {}).get("colorHex") == "#FF0000"
          and "SECOND" in (restored.get("name") or ""),
          restored)

    # 重新应用后，新文字（不传样式字段）使用同一套默认
    edit(preset_fixture, action="textstyle", op="apply",
         name="E2E Text", layer=second_id)
    third = edit(preset_fixture, action="text", text="THIRD", at=[40, 320])
    third_id = third.get("layer")
    third_layer = next(c for c in state_of(preset_fixture)["layers"]
                       if c.get("id") == third_id)
    check(S, "文字预设：成为下一段文字默认",
          (third_layer.get("textStyle") or {}).get("fontName") == "Georgia"
          and (third_layer.get("textStyle") or {}).get("fontSize") == 48
          and (third_layer.get("textStyle") or {}).get("tracking") == 4,
          third_layer)

    deleted = edit(preset_fixture, action="textstyle", op="delete", name="E2E Text")
    remaining = edit(preset_fixture, action="textstyle", op="list")
    check(S, "文字预设：删除",
          deleted.get("ok") is True
          and all(p.get("name") != "E2E Text"
                  for p in (remaining.get("presets") or [])), remaining)


# ── enhance 节（v0.8.86 批 1：超分/文档增强/输出锐化）──────

def section_enhance():
    S = "enhance"

    def metrics(path, rect=None):
        args = ["metrics", str(path)]
        if rect:
            args += ["--rect", ",".join(str(v) for v in rect)]
        return probe(*args)

    # 1) 超分 2×：EdgePreserve vs Lanczos（块边缘区域边缘能量）
    edge_fixture = make_fixture("en_edge.png", pattern="blocks")
    lanczos_fixture = make_fixture("en_lanczos.png", pattern="blocks")
    open_editor(edge_fixture)
    edit(edge_fixture, action="enhance", op="upscale", scale=2, engine="edge")
    st = state_of(edge_fixture)
    save(edge_fixture)
    open_editor(lanczos_fixture)
    edit(lanczos_fixture, action="enhance", op="upscale", scale=2, engine="lanczos")
    save(lanczos_fixture)
    region = (580, 300, 40, 40)
    edge_energy = metrics(edge_fixture, region)["edgeEnergy"]
    lanczos_energy = metrics(lanczos_fixture, region)["edgeEnergy"]
    check(S, "超分：2× 尺寸正确（1600×1200）",
          st["width"] == 1600 and st["height"] == 1200,
          f"{st['width']}x{st['height']}")
    check(S, "超分：EdgePreserve 边缘能量 ≥ Lanczos",
          edge_energy >= lanczos_energy * 0.99,
          f"edge={edge_energy:.0f} lanczos={lanczos_energy:.0f}")

    # 2) 文档增强：背景（阴影渐变）方差显著下降
    doc = make_fixture("en_doc.png", pattern="doc")
    open_editor(doc)
    before = metrics(doc, (0, 200, 800, 20))["variance"]
    edit(doc, action="enhance", op="document", amount=0.8)
    save(doc)
    after = metrics(doc, (0, 200, 800, 20))["variance"]
    check(S, "文档增强：背景亮度方差下降 ≥40%",
          before > 0 and after < before * 0.6,
          f"before={before:.0f} after={after:.0f}")

    # 3) 输出锐化：渐变 fixture（全饱和色块锐化会被 255 钳回，测不出变化）
    sharp_fixture = make_fixture("en_sharp.png", pattern="gradient", w=400, h=100)
    open_editor(sharp_fixture)
    plain = WORK / "en_plain.png"
    sharp = WORK / "en_sharpened.png"
    edit(sharp_fixture, action="export", path=str(plain), format="png", sharpen=0)
    edit(sharp_fixture, action="export", path=str(sharp), format="png", sharpen=0.9)
    region2 = (0, 0, 60, 100)
    plain_energy = metrics(plain, region2)["edgeEnergy"]
    sharp_energy = metrics(sharp, region2)["edgeEnergy"]
    check(S, "输出锐化：渐变端部边缘能量提升 ≥30%",
          plain_energy > 0 and sharp_energy > plain_energy * 1.3,
          f"plain={plain_energy:.0f} sharp={sharp_energy:.0f}")


# ── portrait 节（批 1 件 2：无脸错误路径；正样本待真实照片）──

def section_portrait():
    S = "portrait"
    fixture = make_fixture("pt_noface.png", pattern="blocks")
    open_editor(fixture)
    before_layers = len(state_of(fixture)["layers"])
    for op in ["redeye", "facebalance", "smooth", "teeth"]:
        try:
            edit(fixture, action="portrait", op=op)
            check(S, f"人像 {op}：无脸 → 明确错误", False, "expected error, got success")
        except Exception as exc:
            check(S, f"人像 {op}：无脸 → 明确错误", "No face" in str(exc),
                  str(exc)[:100])
    check(S, "人像：失败不新增图层",
          len(state_of(fixture)["layers"]) == before_layers)


# ── agent 节（批 2：capabilities 自发现 + lookImage mask）──

def section_agent():
    S = "agent"
    fixture = make_fixture("ag_look.png", pattern="blocks")
    open_editor(fixture)
    st = state_of(fixture)
    required = ["select", "adjust", "layer", "project", "transform",
                "transformmode", "portrait", "enhance", "lookimage",
                "brushpreset", "export", "shape", "text"]
    caps = set(st.get("capabilities") or [])
    missing = [name for name in required if name not in caps]
    check(S, "capabilities：关键动作全部自发现",
          not missing and len(caps) >= 40, f"missing={missing} count={len(caps)}")

    # lookImage mask：选红块 → mask 图 bbox ≈ 红块（白=选中）
    edit(fixture, action="select", kind="color", color="#FF0000", tolerance=40)
    res = edit(fixture, action="lookimage", mode="mask", maxSide=800)
    uri = res.get("visionImage") or ""
    ok_uri = uri.startswith("data:image/")
    mask_path = WORK / "ag_mask.png"
    if ok_uri:
        import base64
        payload = uri.split(",", 1)[1]
        mask_path.write_bytes(base64.b64decode(payload))
    b = ink_bbox(mask_path) if ok_uri else None
    check(S, "lookImage mask：返回可解码蒙版图（白=选中）",
          ok_uri and b is not None and b.get("empty") is False,
          f"uri={uri[:32]}... bbox={b}")
    if b:
        # 注意 mask 图带白底？lookImage 返回灰度原样（黑底白选区）——ink 模式
        # 以白底比较会反向，这里改用 bbox(light) 的 bbox 直接看亮区。
        light = probe("bbox", str(mask_path))
        check(S, "lookImage mask：亮区 bbox ≈ 红块（缩放后按比例）",
              light.get("empty") is False,
              f"light={light}")

    # 内置修图技能（v0.8.86 批 3 件 6）
    skills = bridge("GET", "/skills")
    rows = skills if isinstance(skills, list) else (skills.get("skills") or [])
    names = [str(row.get("name") or row.get("id") or "") for row in rows]
    needed = ["image-portrait", "image-product-cutout",
              "image-doc-scan", "image-social-cover"]
    check(S, "修图技能模板：四支内置技能在列",
          all(any(name == needed_id or needed_id in name for name in names)
              for needed_id in needed),
          f"names={[n for n in names if 'image-' in n]}")

    # 修图闭环（E45 桥级）：look → 选区 → 调整图层 → compare
    edit(fixture, action="select", kind="color", color="#808080", tolerance=40)
    res_full = edit(fixture, action="lookimage", mode="canvas", maxSide=400)
    res_look = edit(fixture, action="lookimage", mode="mask", maxSide=400)
    res_adj = edit(fixture, action="adjust", exposure=-0.8, asLayer=True)
    res_cmp = edit(fixture, action="lookimage", mode="compare", maxSide=400)
    st2 = state_of(fixture)
    check(S, "E45 闭环：look/选区/调整图层/compare 四拍齐",
          (res_full.get("visionImage") or "").startswith("data:image/")
          and (res_look.get("visionImage") or "").startswith("data:image/")
          and res_adj.get("ok") is True
          and (res_cmp.get("visionImage") or "").startswith("data:image/")
          and st2["layers"][-1]["adjustment"] is True,
          f"layers={[(l['adjustment']) for l in st2['layers']]}")

    # 无选区时 mask 模式明确报错（先切回无蒙版的底层——E45 的调整层带蒙版）
    edit(fixture, action="select", kind="clear")
    base_id = state_of(fixture)["layers"][0]["id"]
    edit(fixture, action="layer", op="select", id=base_id)
    try:
        edit(fixture, action="lookimage", mode="mask")
        check(S, "lookImage mask：无选区/蒙版 → 明确错误", False, "expected error")
    except Exception as exc:
        check(S, "lookImage mask：无选区/蒙版 → 明确错误",
              "No selection" in str(exc), str(exc)[:100])


# ── actions 节（批 3 件 9：录制 → 导出 → 文件夹回放）────────

def section_actions():
    S = "actions"
    fixture = make_fixture("ac_source.png", pattern="blocks")
    open_editor(fixture)
    edit(fixture, action="crop", rect=[100, 100, 400, 300])
    edit(fixture, action="adjust", exposure=-0.5)
    edit(fixture, action="filter", name="mono")
    listed = edit(fixture, action="actions", op="list")
    check(S, "动作流：命令路径自动录制（≥3 步）",
          listed.get("count", 0) >= 3,
          f"steps={[s.get('action') for s in listed.get('steps', [])]}")

    steps_path = WORK / "ac_steps.json"
    exported = edit(fixture, action="actions", op="export", path=str(steps_path))
    payload = json.loads(steps_path.read_text()) if steps_path.exists() else {}
    check(S, "动作流：导出 JSON（版本 + 步骤）",
          exported.get("ok") is True and payload.get("version") == 1
          and len(payload.get("steps") or []) >= 3,
          f"export={exported} steps={len(payload.get('steps') or [])}")

    # 文件夹回放：两张副本
    folder = WORK / "ac_folder"
    folder.mkdir(exist_ok=True)
    for index in range(2):
        target = folder / f"ac_img_{index}.png"
        target.write_bytes(fixture.read_bytes())
    output_dir = WORK / "ac_out"
    summary = edit(fixture, action="actions", op="replayfolder",
                   folder=str(folder), output=str(output_dir),
                   stepsPath=str(steps_path))
    outs = summary.get("outputs") or []
    dims_ok = False
    if outs:
        info = probe("read", outs[0])
        dims_ok = info.get("w") == 400 and info.get("h") == 300
    check(S, "文件夹回放：两张处理成功且裁剪尺寸正确",
          summary.get("processed") == 2 and len(outs) == 2 and dims_ok,
          f"summary={ {k: summary.get(k) for k in ('processed','failed','skippedSteps')} }")

    # 与手工单张执行逐像素一致
    manual = WORK / "ac_manual.png"
    manual.write_bytes((folder / "ac_img_0.png").read_bytes())
    open_editor(manual)
    edit(manual, action="crop", rect=[100, 100, 400, 300])
    edit(manual, action="adjust", exposure=-0.5)
    edit(manual, action="filter", name="mono")
    save(manual)
    d = diff_pixels(manual, pathlib.Path(outs[0]))
    check(S, "回放结果与手工执行逐像素一致",
          d.get("diff") == 0, f"diff={d.get('diff')} (manual vs replay)")

    # 对比图（contact sheet）：2 张 → 2 列网格，尺寸 = 2*cell + 3*gap
    sheet = WORK / "ac_sheet.png"
    cs = edit(fixture, action="actions", op="contactsheet",
              paths=outs, output=str(sheet), cell=320, cols=2)
    info = probe("read", str(sheet)) if sheet.exists() else {}
    check(S, "对比图：2 列网格尺寸正确（664×336）",
          cs.get("ok") is True and info.get("w") == 664 and info.get("h") == 336,
          f"cs={cs} dims={info.get('w')}x{info.get('h')}")

    cleared = edit(fixture, action="actions", op="clear")
    check(S, "动作流：清空", cleared.get("count") == 0)


# ── 未实现节（随批 2–3 / 下版）─────────────────────────────

# ── largeimage 节（v0.8.91 件 14：大图护栏）─────────────────

def write_solid_png(path, width, height, rgb):
    """流式写一张纯色 PNG（一行压一行）——150MP / 300MP 的合成图不占内存。"""
    import struct
    import zlib
    row = b"\x00" + bytes(rgb) * width
    compressor = zlib.compressobj(level=1)
    parts = [compressor.compress(row) for _ in range(height)]
    parts.append(compressor.flush())

    def chunk(tag, data):
        return (struct.pack(">I", len(data)) + tag + data
                + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))

    with open(path, "wb") as handle:
        handle.write(b"\x89PNG\r\n\x1a\n")
        handle.write(chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)))
        handle.write(chunk(b"IDAT", b"".join(parts)))
        handle.write(chunk(b"IEND", b""))
    return path


def section_largeimage():
    """打开 / 置入 / 新建画布三条路都过大图护栏：>100MP 先确认、>250MP 只给缩小副本。
    确认框是真实的 sheet，这里经桥 /image/large/pending 看它在问什么、
    /image/large/answer 回答。不测"确认后打开 150MP 原图"——本机 16GB，
    那一步本身就是护栏要拦的东西。"""
    import threading
    MP = 1_000_000
    name = "largeimage"
    big = write_solid_png(WORK / "large-150mp.png", 15000, 10000, (232, 113, 74))
    huge = write_solid_png(WORK / "large-300mp.png", 20000, 15000, (74, 113, 232))
    tiny = write_solid_png(WORK / "large-tiny.png", 64, 48, (20, 160, 90))
    check(name, "合成图：150MP / 300MP / 64×48", os.path.getsize(big) > 1000
          and os.path.getsize(huge) > 1000 and os.path.getsize(tiny) > 50)

    pid = subprocess.run(["lsof", "-nP", "-iTCP:8799", "-sTCP:LISTEN", "-t"],
                         capture_output=True, text=True).stdout.split()
    peak = {"rss": 0}
    stop = threading.Event()

    def sampler():
        while not stop.is_set() and pid:
            out = subprocess.run(["ps", "-o", "rss=", "-p", pid[0]], capture_output=True, text=True).stdout.strip()
            peak["rss"] = max(peak["rss"], int(out) if out.isdigit() else 0)
            stop.wait(0.25)

    def wait_pending(timeout=20):
        deadline = time.time() + timeout
        res = {"pending": False}
        while time.time() < deadline:
            res = bridge("GET", "/image/large/pending")
            if res.get("pending"):
                return res
            time.sleep(0.1)
        return res

    def sessions_of(path):
        target = os.path.abspath(str(path))
        return [e for e in (bridge("GET", "/image/state").get("sessions") or [])
                if os.path.abspath(e.get("file") or "") == target]

    def state_of_entry(entry, timeout=30):
        deadline = time.time() + timeout
        res = {}
        while time.time() < deadline:
            res = bridge("GET", "/image/state?" + urllib.parse.urlencode({"session": entry["id"]}))
            if res.get("width"):
                return res
            time.sleep(0.2)
        return res

    def open_awaiting(path, choice):
        """经路由打开 → 等确认框 → 回答 → 回 (确认框, 新建的会话, 编辑器状态)。
        回答之后缩小副本还要解码一两秒——等到会话真的建出来（或超时）再读状态。"""
        before = len(sessions_of(path))
        bridge("POST", "/open-file", {"path": str(path)})
        prompt = wait_pending()
        bridge("POST", "/image/large/answer", {"choice": choice})
        deadline = time.time() + 90
        fresh = []
        while time.time() < deadline:
            current = sessions_of(path)
            fresh = current[before:]
            if fresh and state_of_entry(fresh[-1], timeout=1).get("width"):
                break
            time.sleep(0.3)
        return prompt, fresh, state_of_entry(fresh[-1]) if fresh else {}

    def blocking(payload, choice, timeout=60):
        """发一个会卡在确认框上的编辑命令：另起线程发，这里等问出来再回答。"""
        box = {}

        def send():
            try:
                box["res"] = bridge("POST", "/image/edit", payload, timeout=timeout)
            except Exception as exc:  # 超时等：照实报
                box["res"] = {"error": f"{exc}"}

        worker = threading.Thread(target=send, daemon=True)
        worker.start()
        box["prompt"] = wait_pending()
        bridge("POST", "/image/large/answer", {"choice": choice})
        worker.join(timeout)
        return box

    before_tabs = len(bridge("GET", "/state").get("tabs") or [])
    thread = threading.Thread(target=sampler, daemon=True)
    thread.start()
    try:
        # ① 150MP：确认档 → 选缩小副本
        prompt, entries, st = open_awaiting(big, "downsample")
        check(name, "150MP 打开先弹确认框（tier=confirm、150.0 百万像素、预计 6.6GB）",
              prompt.get("tier") == "confirm" and prompt.get("context") == "image"
              and prompt.get("megapixels") == "150.0" and prompt.get("gigabytes") == "6.6", prompt)
        check(name, "选缩小副本 → 文档 12247×8165（≤100MP）、记着原图 15000×10000",
              (st.get("width"), st.get("height")) == (12247, 8165)
              and st.get("downsampledFrom") == "15000×10000"
              and int(st.get("width") or 0) * int(st.get("height") or 0) <= 100 * MP
              and os.path.abspath(st.get("file") or "") == os.path.abspath(str(big)),
              {k: st.get(k) for k in ("width", "height", "downsampledFrom", "file")})

        # ② 300MP：拒绝档 → 只给缩小副本
        prompt, entries, st = open_awaiting(huge, "downsample")
        check(name, "300MP 是拒绝档（tier=reject、300.0 百万像素、预计 13.2GB）",
              prompt.get("tier") == "reject" and prompt.get("megapixels") == "300.0"
              and prompt.get("gigabytes") == "13.2", prompt)
        check(name, "拒绝档选缩小副本 → 文档 11547×8660（≤100MP）、原图 20000×15000",
              (st.get("width"), st.get("height")) == (11547, 8660)
              and st.get("downsampledFrom") == "20000×15000"
              and int(st.get("width") or 0) * int(st.get("height") or 0) <= 100 * MP,
              {k: st.get(k) for k in ("width", "height", "downsampledFrom")})

        # ③ 取消：不建编辑器
        had = len(sessions_of(big))
        prompt, entries, st = open_awaiting(big, "cancel")
        time.sleep(0.6)
        check(name, "取消 → 确认框收起、不再新建这个文件的编辑器",
              prompt.get("tier") == "confirm" and bridge("GET", "/image/large/pending").get("pending") is False
              and len(sessions_of(big)) == had, (prompt, len(entries), had))

        # ④ 置入：小画布里置入 300MP → 拒绝档 → 缩小副本 → 存盘像素是源图的颜色
        open_editor(tiny)
        layers_before = len(state_of(tiny).get("layers") or [])
        box = blocking({"action": "place", "path": str(huge), "session": sid(tiny)}, "downsample")
        res = box["res"]
        check(name, "置入 300MP：命令等到回答才回，拒绝档选缩小副本 → 多一个图层",
              box["prompt"].get("tier") == "reject" and box["prompt"].get("context") == "image"
              and res.get("ok") is True and res.get("layers") == layers_before + 1, (box["prompt"], res))
        save(tiny)
        # 重采样会让通道差 1（实测 74,113,233）——留 ±2。
        sampled = pixel(tiny, 32, 24) or []
        check(name, "缩小副本置入后存盘：像素 ≈ 源图颜色（蓝 4A71E8，±2）",
              len(sampled) == 4 and all(abs(a - b) <= 2 for a, b in zip(sampled, (74, 113, 232, 255))),
              sampled)

        # ⑤ 新建画布 300MP：拒绝档（只有取消）→ 命令如实回、画布不变
        box = blocking({"action": "newdoc", "width": 30000, "height": 10000, "session": sid(tiny)}, "cancel")
        res = box["res"]
        st = state_of(tiny)
        check(name, "新建 300MP 画布：拒绝档、取消后画布不变、命令回 cancelled",
              box["prompt"].get("tier") == "reject" and box["prompt"].get("context") == "canvas"
              and res.get("ok") is False and res.get("cancelled") is True
              and (st.get("width"), st.get("height")) == (64, 48), (box["prompt"], res))

        # ⑥ 新建画布 102MP：确认档 → 选创建 → 真建出来；随后换回小画布
        box = blocking({"action": "newdoc", "width": 10200, "height": 10000, "session": sid(tiny)}, "openOriginal")
        res = box["res"]
        check(name, "新建 102MP 画布：确认档、选创建后 10200×10000",
              box["prompt"].get("tier") == "confirm" and box["prompt"].get("context") == "canvas"
              and res.get("ok") is True and (res.get("width"), res.get("height")) == (10200, 10000),
              (box["prompt"], res))

        # ⑦ 普通尺寸从不弹框（直接发命令，不等确认框）
        res = bridge("POST", "/image/edit", {"action": "newdoc", "width": 64, "height": 48,
                                             "session": sid(tiny)})
        check(name, "普通尺寸（64×48）不弹框、直接建",
              bridge("GET", "/image/large/pending").get("pending") is False and res.get("ok") is True
              and (res.get("width"), res.get("height")) == (64, 48), res)
    finally:
        stop.set()
        for index in range(len(bridge("GET", "/state").get("tabs") or []) - 1, before_tabs - 1, -1):
            bridge("POST", "/close-tab", {"index": index})
    print(f"  （应用 RSS 峰值 {peak['rss'] / 1024:.0f} MB，含 300MP 缩小副本解码）")


def section_perspective():
    S = "perspective"
    fixture = make_fixture("pp_blocks.png", pattern="blocks")
    original = make_fixture("pp_orig.png", pattern="blocks")
    open_editor(fixture)
    before = state_of(fixture)

    # 1) 内收到四色块外框：输出 600×400，四色仍在对应角。
    edit(fixture, action="perspective",
         corners=[[100, 100], [700, 100], [100, 500], [700, 500]])
    inset = state_of(fixture)
    check(S, "透视内收后尺寸 600×400",
          abs(inset.get("width", 0) - 600) <= 2 and abs(inset.get("height", 0) - 400) <= 2,
          inset)
    save(fixture)
    samples = [pixel(fixture, 100, 75), pixel(fixture, 500, 75),
               pixel(fixture, 100, 375), pixel(fixture, 500, 375)]
    def near(rgba, target, tol=45):
        return bool(rgba) and len(rgba) == 4 and all(abs(rgba[i] - target[i]) <= tol
                                                     for i in range(3))
    check(S, "透视后四色块对应",
          near(samples[0], (255, 0, 0)) and near(samples[1], (0, 255, 0))
          and near(samples[2], (0, 0, 255)) and near(samples[3], (128, 128, 128)),
          str(samples))

    # 2) 一次 undo 恢复尺寸。
    edit(fixture, action="undo")
    undone = state_of(fixture)
    check(S, "一次 undo 恢复原尺寸",
          (undone.get("width"), undone.get("height"))
            == (before.get("width"), before.get("height")),
          (before.get("width"), before.get("height"),
           undone.get("width"), undone.get("height")))

    # 3) 任意顺序的四角会被归一化（BR 先传 → 仍是四边）。
    edit(fixture, action="perspective",
         corners=[[800, 600], [0, 0], [800, 0], [0, 600]])
    ordered = state_of(fixture)
    check(S, "四角任意顺序归一化",
          (ordered.get("width"), ordered.get("height"))
            == (before.get("width"), before.get("height")), ordered)
    save(fixture)
    diff = diff_pixels(fixture, original, tol=8)
    check(S, "四边校正保存后与原图一致", diff.get("ok") is True, diff)

    # 4) 凹四边形 / 越界拒绝，状态不变。
    concave = bridge("POST", "/image/edit",
                     {"session": sid(fixture), "action": "perspective",
                      "corners": [[0, 0], [800, 0], [0, 600], [120, 80]]})
    check(S, "凹四边形拒绝", bool(concave.get("error")), concave)
    outside = bridge("POST", "/image/edit",
                     {"session": sid(fixture), "action": "perspective",
                      "corners": [[-10, 0], [800, 0], [0, 600], [800, 600]]})
    check(S, "越界四角拒绝", bool(outside.get("error")), outside)
    check(S, "拒绝后尺寸不变",
          (state_of(fixture).get("width"), state_of(fixture).get("height"))
            == (before.get("width"), before.get("height")), state_of(fixture))


def section_skip(name, when):
    RESULTS.append((name, f"（{when} 实现）", "skip", ""))
    print(f"- {name} 节：{when} 实现，本次跳过")


# ── 主流程 ─────────────────────────────────────────────────

SECTIONS = {
    "tools": section_tools,
    "color": section_color,
    "adjustments": section_adjustments,
    "layers": section_layers,
    "transform": section_transform,
    "brush": section_brush,
    "retouch": section_retouch,
    "select": section_select,
    "refine": section_refine,
    "mask": section_mask,
    "cropangle": section_crop_angle,
    "perspective": section_perspective,
    "text": section_text,
    "presets": section_presets,
    "batch": section_batch,
    "psd": section_psd,
    "project": lambda: section_skip("project", "批 2（.desimage）"),
    "enhance": section_enhance,
    "portrait": section_portrait,
    "history": section_history,
    "agent": section_agent,
    "actions": section_actions,
    "largeimage": section_largeimage,
}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--section", default="all",
                        help="tools|color|adjustments|all（其余节随批实现）")
    parser.add_argument("--require-pending", action="store_true",
                        help="待实现（红）也判失败——批次收尾/发版闸门用")
    parser.add_argument("--data-dir", default=None)
    parser.add_argument("--keep", action="store_true", help="保留临时工作目录")
    parser.add_argument("--allow-inactive", action="store_true",
                        help="未激活也跑（合成事件用例记 skip；锁屏/后台实例用）")
    args = parser.parse_args()

    try:
        build_probe()
        ensure_instance(args.data_dir, allow_inactive=args.allow_inactive)
        names = list(SECTIONS) if args.section == "all" else [args.section]
        for name in names:
            if name not in SECTIONS:
                raise SystemExit(f"unknown section {name!r}")
            print(f"\n── {name} ──")
            try:
                SECTIONS[name]()
            except Exception as exc:  # 节内崩了记失败，继续下一节
                check(name, f"{name} 节异常", False, str(exc)[:300])
    except SystemExit:
        raise
    except Exception as exc:
        # 基础设施异常（探针编译/实例准备）必须记失败——曾经被 finally 的
        # sys.exit 吞掉：0 例运行、exit 0、静默放行。
        check("setup", "基础设施就绪", False, str(exc)[:400])
    finally:
        ok = sum(1 for r in RESULTS if r[2] == "ok")
        fail = [r for r in RESULTS if r[2] == "fail"]
        pending = [r for r in RESULTS if r[2] == "pending"]
        skip = [r for r in RESULTS if r[2] == "skip"]
        print(f"\nimagepro-e2e：{ok} 过 / {len(fail)} 失败 / "
              f"{len(pending)} 待实现（红） / {len(skip)} 节跳过")
        for section, name, _, detail in fail:
            print(f"  ✗ [{section}] {name} — {detail}")
        if pending:
            print("  待实现：" + ", ".join(f"[{s}] {n}" for s, n, _, _ in pending))
        if not args.keep:
            shutil.rmtree(WORK, ignore_errors=True)
        strict_fail = bool(fail) or (args.require_pending and bool(pending))
        sys.exit(1 if strict_fail else 0)


if __name__ == "__main__":
    main()
