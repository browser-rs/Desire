#!/usr/bin/env python3
"""OpenRaster `.ora` 导入/导出 E2E（v0.9.29 ⑥-1）。

导出分层 `.ora`（mimetype 未压缩、stack.xml、data/*.png、mergedimage.png）、
zip 结构校验、重新载入还原图层属性与合成像素、覆盖导出生成 `.ora.bak`、
非法/危险 zip 拒绝与坏层跳过 warning。

用法：python3 tests/image-ora-e2e.py（bash tests/run-targeted.sh image-ora）
前置：封闭实例（run-targeted 起）与 ffmpeg。
"""
import hashlib
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def open_editor(path):
    res = call("POST", "/open-file", {"path": str(path)})
    target = str(pathlib.Path(path).resolve())
    deadline = time.time() + 20
    while time.time() < deadline:
        st = call("GET", "/image/state")
        for entry in st.get("sessions") or []:
            if str(pathlib.Path(entry.get("file") or "").resolve()) == target:
                return entry.get("id")
        time.sleep(0.25)
    raise RuntimeError(f"editor did not open {path}: {res}")


def state(sid):
    raw = call("GET", "/image/state?" + urllib.parse.urlencode({"session": sid}))
    return raw


def edit(sid, **body):
    payload = dict(body)
    payload["session"] = sid
    res = call("POST", "/image/edit", payload)
    if res.get("error") or res.get("ok") is False:
        raise RuntimeError(f"edit {body.get('action')}: {res}")
    return res


def edit_raw(sid, **body):
    payload = dict(body)
    payload["session"] = sid
    return call("POST", "/image/edit", payload)


def make_png(path, color, size="160x100"):
    subprocess.run([FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
                    "-f", "lavfi", "-i", f"color=c={color}:s={size}",
                    "-frames:v", "1", str(path)], check=True, capture_output=True,
                   timeout=60)
    return path


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def write_zip(path, entries):
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as zf:
        for name, data in entries.items():
            zf.writestr(name, data)
    return path


def png_bytes(path):
    return pathlib.Path(path).read_bytes()


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-ora-"))
    try:
        source = make_png(folder / "source.png", "red")
        sid = open_editor(source)
        st = state(sid)
        ok("打开源图片编辑器", st.get("ok") is True and st.get("width") == 160
           and st.get("height") == 100, str(st)[:200])

        edit(sid, action="layer", op="name", name="Base")
        edit(sid, action="layer", op="add", name="Overlay")
        edit(sid, action="fill", color="#0000FFFF")
        edit(sid, action="move", dx=20, dy=10)
        edit(sid, action="layer", op="opacity", opacity=0.5)
        edit(sid, action="layer", op="blend", blend="multiply")
        edit(sid, action="layer", op="add", name="Hidden")
        edit(sid, action="fill", color="#00FF00FF")
        edit(sid, action="layer", op="visible", visible=False)
        st = state(sid)
        names = [layer.get("name") for layer in st.get("layers") or []]
        ok("准备 3 层（Base / Overlay 0.5×multiply+offset / Hidden 不可见）",
           names == ["Base", "Overlay", "Hidden"] or set(names) == {"Base", "Overlay", "Hidden"},
           names)
        overlay = next(l for l in st["layers"] if l["name"] == "Overlay")
        hidden = next(l for l in st["layers"] if l["name"] == "Hidden")
        ok("准备态回显 offset/opacity/blend/visible",
           abs(overlay["offsetX"] - 20) <= 1 and abs(overlay["offsetY"] - 10) <= 1
           and abs(overlay["opacity"] - 0.5) < 0.01
           and overlay["blend"] == "multiply" and hidden["visible"] is False,
           (overlay, hidden))

        ora = folder / "roundtrip.ora"
        exported = edit(sid, action="export", path=str(ora), format="ora")
        ok("导出 .ora 成功并回执层数/跳过/warnings",
           exported.get("ok") is True and ora.is_file()
           and exported.get("layers") == 3 and exported.get("skipped") == 0
           and isinstance(exported.get("warnings"), list), exported)
        ok("unzip -t 校验压缩包完整",
           subprocess.run(["/usr/bin/unzip", "-t", str(ora)],
                          capture_output=True).returncode == 0)

        zf = zipfile.ZipFile(ora)
        names_in_zip = zf.namelist()
        mime_info = zf.getinfo("mimetype")
        mime = zf.read("mimetype")
        stack_xml = zf.read("stack.xml")
        data_pngs = [n for n in names_in_zip
                     if n.startswith("data/") and n.lower().endswith(".png")]
        ok("包结构：mimetype 原样未压缩、stack.xml、mergedimage、3 个 PNG",
           mime == b"image/openraster"
           and mime_info.compress_type == zipfile.ZIP_STORED
           and "stack.xml" in names_in_zip
           and "mergedimage.png" in names_in_zip
           and len(data_pngs) == 3, (mime, mime_info.compress_type, names_in_zip))

        root = ET.fromstring(stack_xml)
        layers_xml = root.findall(".//layer")
        by_name = {el.get("name"): el for el in layers_xml}
        ok("stack.xml 根属性与 3 层名称",
           root.tag == "image" and root.get("w") == "160" and root.get("h") == "100"
           and len(layers_xml) == 3
           and set(by_name) == {"Base", "Overlay", "Hidden"}
           and all(el.get("src") in data_pngs for el in layers_xml),
           ET.tostring(root, encoding="unicode")[:400])
        overlay_el = by_name.get("Overlay", {})
        hidden_el = by_name.get("Hidden", {})
        ok("stack.xml 保存 opacity/visible/offset/composite-op",
           abs(float(overlay_el.get("opacity", "0")) - 0.5) < 0.01
           and abs(float(overlay_el.get("x", "0")) - 20) <= 1
           and abs(float(overlay_el.get("y", "0")) - 10) <= 1
           and overlay_el.get("composite-op") == "svg:multiply"
           and hidden_el.get("visibility") == "hidden"
           and hidden_el.get("composite-op") == "svg:normal", (overlay_el.attrib if overlay_el != {} else {}))

        merged_bytes = zf.read("mergedimage.png")
        merged_path = folder / "merged.png"
        merged_path.write_bytes(merged_bytes)

        # 重新载入：同会话 load .ora。
        loaded = edit(sid, action="load", path=str(ora))
        st2 = state(sid)
        layers2 = st2.get("layers") or []
        names2 = [l.get("name") for l in layers2]
        ov2 = next((l for l in layers2 if l.get("name") == "Overlay"), None)
        hd2 = next((l for l in layers2 if l.get("name") == "Hidden"), None)
        ok("重新载入 .ora 还原层数/顺序/名称",
           loaded.get("ok") is True and len(layers2) == 3
           and set(names2) == {"Base", "Overlay", "Hidden"}, names2)
        ok("重新载入还原 offset/opacity/blend/visibility",
           ov2 is not None and hd2 is not None
           and abs(ov2.get("offsetX", 0) - 20) <= 1
           and abs(ov2.get("offsetY", 0) - 10) <= 1
           and abs(ov2.get("opacity", 0) - 0.5) < 0.01
           and ov2.get("blend") == "multiply" and hd2.get("visible") is False,
           (ov2, hd2))

        # 合成像素对照：原始 mergedimage 与重新导出 PNG 对比原始字节。
        round_png = folder / "roundtrip.png"
        edit(sid, action="export", path=str(round_png), format="png")
        raw_merged = subprocess.run(
            [FFMPEG, "-hide_banner", "-loglevel", "error", "-i", str(merged_path),
             "-f", "rawvideo", "-pix_fmt", "rgba", "-"],
            capture_output=True, timeout=60).stdout
        raw_round = subprocess.run(
            [FFMPEG, "-hide_banner", "-loglevel", "error", "-i", str(round_png),
             "-f", "rawvideo", "-pix_fmt", "rgba", "-"],
            capture_output=True, timeout=60).stdout
        ok("重新载入后的合成像素与包内 mergedimage 一致",
           len(raw_merged) == 160 * 100 * 4 and raw_merged == raw_round,
           f"len {len(raw_merged)}/{len(raw_round)}")

        # 覆盖导出：旧目标生成 .ora.bak，且 bak 与旧文件逐字节一致。
        old_hash = sha(ora)
        edit(sid, action="layer", op="opacity", opacity=0.25)
        edit(sid, action="export", path=str(ora), format="ora")
        bak = folder / "roundtrip.ora.bak"
        ok("覆盖已有 .ora 生成 .ora.bak 且等于旧文件",
           bak.is_file() and sha(bak) == old_hash and sha(ora) != old_hash,
           (bak.is_file(), sha(bak) == old_hash))

        # 非法包 / 坏层边界：closer 检查 current session 仍可用。
        source_hash = sha(source)
        bad_mime = folder / "bad-mime.ora"
        write_zip(bad_mime, {"mimetype": "application/zip", "stack.xml":
                             '<image version="0.0.3" w="10" h="10"><stack/></image>'})
        no_mime = folder / "no-mime.ora"
        write_zip(no_mime, {"stack.xml": '<image version="0.0.3" w="10" h="10"><stack/></image>'})
        bad_xml = folder / "bad-xml.ora"
        write_zip(bad_xml, {"mimetype": b"image/openraster", "stack.xml": "<image"})
        unsafe_zip = folder / "unsafe-entry.ora"
        write_zip(unsafe_zip, {"mimetype": b"image/openraster",
                               "stack.xml": '<image version="0.0.3" w="10" h="10"><stack/></image>',
                               "../evil.png": b"x"})
        unsafe_src = folder / "unsafe-src.ora"
        write_zip(unsafe_src, {"mimetype": b"image/openraster",
                               "stack.xml": '<image version="0.0.3" w="10" h="10"><stack>'
                                            '<layer name="x" src="../evil.png"/></stack></image>',
                               "data/a.png": png_bytes(source)})
        huge = folder / "huge.ora"
        write_zip(huge, {"mimetype": b"image/openraster",
                         "stack.xml": '<image version="0.0.3" w="20000" h="6000"><stack/></image>'})
        for bad in [bad_mime, no_mime, bad_xml, unsafe_zip, unsafe_src, huge]:
            res = edit_raw(sid, action="load", path=str(bad))
            ok(f"拒绝非法包 {bad.name}", res.get("ok") is False or bool(res.get("error")),
               str(res)[:200])
        ok("非法包失败不破坏当前文档且源图片未被修改",
           state(sid).get("ok") is True and sha(source) == source_hash)

        # 坏层跳过 warning：一份好层 + 一份非 PNG 层仍可打开（只保留好层）。
        good_png = png_bytes(source)
        skipped = folder / "skip-bad-layer.ora"
        write_zip(skipped, {
            "mimetype": b"image/openraster",
            "stack.xml": '<image version="0.0.3" w="160" h="100"><stack>'
                         '<layer name="Good" src="data/good.png"/>'
                         '<layer name="Broken" src="data/broken.png"/>'
                         '</stack></image>',
            "data/good.png": good_png,
            "data/broken.png": b"not-a-png",
        })
        res = edit_raw(sid, action="load", path=str(skipped))
        st_skip = state(sid)
        ok("损坏单层跳过并保留其余层（warning 路径）",
           res.get("ok") is True
           and [l.get("name") for l in st_skip.get("layers") or []] == ["Good"],
           (res, [l.get("name") for l in st_skip.get("layers") or []]))

        # /open-file 直接打开 .ora 走分层导入（新标签/会话）。
        sid2 = open_editor(ora)
        st_new = state(sid2)
        ok("/open-file 打开 .ora 进入 ImagePro 分层文档",
           st_new.get("ok") is True and len(st_new.get("layers") or []) == 3,
           str(st_new)[:200])
    finally:
        shutil.rmtree(folder, ignore_errors=True)
    failed = [label for label, good in checks if not good]
    print(f"\nOpenRaster E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
