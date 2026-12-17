#!/usr/bin/env python3
"""PSD/OpenRaster 导出降级摘要 E2E（v0.9.32 I-02）。

16-bit 4×4 PNG → 打开编辑器 → 加矢量蒙版 → 导出 PSD（桥回执 exportReport /
notices 矢量蒙版展平 + 旧 downgradedTo8Bit 保留）→ 导出 OpenRaster（bit-depth
降级 + 蒙版未导出 + 旧字段保留）→ 无降级普通 8-bit 文档 PSD 报告为空 →
导出文件/zip 不变；imageexportreport 离屏快照可拍。

前置：封闭实例（run-targeted 起）。不占前台。
用法：python3 tests/image-export-integrity-e2e.py
"""
import json
import pathlib
import shutil
import struct
import sys
import tempfile
import time
import urllib.request
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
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


def chunk(tag, data):
    return (struct.pack(">I", len(data)) + tag + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))


def make_png(path, width, height, pixel, depth=16):
    rows = []
    for _ in range(height):
        row = bytearray([0])
        for _ in range(width):
            r, g, b, a = pixel
            if depth == 16:
                row += struct.pack(">HHHH", r, g, b, a)
            else:
                row += bytes((r, g, b, a))
        rows.append(bytes(row))
    raw = (b"\x89PNG\r\n\x1a\n"
           + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, depth, 6, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress(b"".join(rows)))
           + chunk(b"IEND", b""))
    pathlib.Path(path).write_bytes(raw)


def open_session(path):
    call("POST", "/open-file", {"path": str(path)})
    target = pathlib.Path(path).resolve()
    end = time.time() + 20
    while time.time() < end:
        st = call("GET", "/image/state")
        for entry in st.get("sessions") or []:
            if pathlib.Path(entry.get("file") or "").resolve() == target:
                return entry.get("id")
        time.sleep(0.25)
    return None


def edit(session, **body):
    return call("POST", "/image/edit", {"session": session, **body})


def main() -> int:
    guard_single_dev_instance()
    if (call("GET", "/state").get("startup") or {}).get("prefs") != "isolated":
        print("✗ 需要封闭实例")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-export-integrity-"))
    src16 = folder / "source16.png"
    src8 = folder / "source8.png"
    psd = folder / "out.psd"
    ora = folder / "out.ora"
    plain_psd = folder / "plain.psd"
    try:
        make_png(src16, 4, 4, (0x8000, 0x4000, 0xC000, 0xFFFF), depth=16)
        make_png(src8, 4, 4, (120, 160, 200, 255), depth=8)
        sid = open_session(src16)
        ok("打开 16-bit PNG 编辑器", bool(sid), sid)
        st = call("GET", f"/image/state?session={sid}")
        ok("编辑器为 16-bit 文档", (st.get("pixelFormat") or {}).get("bitDepth") == 16, st)
        if not sid:
            return 1
        layer = next((l for l in st.get("layers") or [] if l.get("active")), None)
        ok("存在活动图层", layer is not None)
        if not layer:
            return 1
        masked = edit(sid, action="vectormask", points=[
            {"x": 0.1, "y": 0.1}, {"x": 0.9, "y": 0.1},
            {"x": 0.9, "y": 0.9}, {"x": 0.1, "y": 0.9}])
        ok("添加矢量蒙版", masked.get("ok") is True, masked)

        # PSD 导出
        r_psd = edit(sid, action="export", path=str(psd), format="psd")
        rep = r_psd.get("exportReport") or {}
        notices = {n.get("code"): n.get("count") for n in rep.get("notices") or []}
        ok("PSD 导出成功并回统一 exportReport",
           r_psd.get("ok") is True and psd.is_file()
           and rep.get("format") == "psd" and rep.get("layers", 0) >= 1,
           r_psd)
        ok("PSD 报告含 vector-mask-flattened 且 hasLoss",
           rep.get("hasLoss") is True and notices.get("vector-mask-flattened") == 1
           and notices.get("bit-depth-downgraded") is None, rep)
        ok("PSD 旧回执键保留且与报告一致",
           r_psd.get("downgradedTo8Bit") == rep.get("downgradedTo8Bit"),
           (r_psd.get("downgradedTo8Bit"), rep.get("downgradedTo8Bit")))
        ok("PSD 文件头合法（8BPS）", psd.is_file() and psd.read_bytes()[:4] == b"8BPS",
           psd.read_bytes()[:4] if psd.is_file() else b"")

        # ORA 导出
        r_ora = edit(sid, action="export", path=str(ora), format="ora")
        rep_ora = r_ora.get("exportReport") or {}
        notices_ora = {n.get("code"): n.get("count") for n in rep_ora.get("notices") or []}
        ok("ORA 导出成功并回统一 exportReport",
           r_ora.get("ok") is True and ora.is_file()
           and rep_ora.get("format") == "ora" and rep_ora.get("layers", 0) >= 1,
           r_ora)
        ok("ORA 报告含 bit-depth-downgraded 与 mask-omitted",
           rep_ora.get("hasLoss") is True
           and notices_ora.get("bit-depth-downgraded") == 1
           and notices_ora.get("mask-omitted") == 1
           and rep_ora.get("downgradedTo8Bit") is True, rep_ora)
        ok("ORA 旧回执字段保留",
           isinstance(r_ora.get("layers"), int) and isinstance(r_ora.get("groups"), int)
           and isinstance(r_ora.get("skipped"), int)
           and isinstance(r_ora.get("warnings"), list)
           and r_ora.get("downgradedTo8Bit") is True
           and len(r_ora.get("warnings") or []) >= 2, r_ora)
        ok("ORA 压缩包完整", ora.is_file()
           and __import__("subprocess").run(
               ["/usr/bin/unzip", "-t", str(ora)], capture_output=True).returncode == 0)
        ok("报告不泄漏图层名/路径",
           str(layer.get("name") or "Layer") not in json.dumps(rep, ensure_ascii=False)
           and str(src16) not in json.dumps(rep_ora, ensure_ascii=False),
           (layer.get("name"), rep_ora))

        # 无降级普通 8-bit 文档：PSD hasLoss=false / notices 空
        sid2 = open_session(src8)
        ok("打开 8-bit 普通文档", bool(sid2), sid2)
        if sid2:
            plain = edit(sid2, action="export", path=str(plain_psd), format="psd")
            prep = plain.get("exportReport") or {}
            ok("普通文档 PSD 报告 hasLoss=false 且 notices 为空",
               plain.get("ok") is True and prep.get("hasLoss") is False
               and prep.get("notices") == [] and plain.get("downgradedTo8Bit") is False,
               plain)

        # 报告 Sheet 快照
        snap = call("GET", "/panel/snapshot?name=imageexportreport&width=500&height=460")
        ok("imageexportreport 离屏快照可拍",
           bool(snap.get("path")) and pathlib.Path(snap.get("path", "")).is_file()
           and snap.get("hasLoss") is True
           and "vector-mask-flattened" in (snap.get("notices") or []), snap)
    finally:
        shutil.rmtree(folder, ignore_errors=True)
    failed = [label for label, passed in checks if not passed]
    print(f"\nPSD/ORA 导出降级摘要 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
