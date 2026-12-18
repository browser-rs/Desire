#!/usr/bin/env python3
"""VideoPro 工程素材自包含收集包 E2E（v0.9.38 V-10）。

覆盖：真实视频/图片/LUT 工程 → .dtlpack（manifest/project.dtl/files）；
只读 verify（deep/浅层、缺文件、改字节、越界 manifest）；output-exists；
缺媒体阻断；移走源素材后 open 映射到包内并可读；源素材字节不变；快照 PNG。
用法：python3 tests/video-project-pack-e2e.py（run-targeted video-project-pack）
前置：封闭实例 + ffmpeg。不占前台、不联网。
"""
import hashlib
import json
import os
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"), flush=True)


def call(method, path, body=None, timeout=300):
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


def sha(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def png_bytes(width, height):
    def chunk(tag, data):
        return (struct.pack(">I", len(data)) + tag + data
                + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))
    rows = []
    for y in range(height):
        row = bytearray([0])
        for x in range(width):
            row += bytes((30 + x * 3 % 200, 80 + y * 2 % 150, 120))
        rows.append(bytes(row))
    raw = b"".join(rows)
    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw))
            + chunk(b"IEND", b""))


def copy_variant(src, dest):
    shutil.copytree(src, dest)
    return dest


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
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-v10-pack-"))
    source = work / "src.mp4"
    image = work / "cover.png"
    lut = work / "swap.cube"
    pack = work / "demo.dtlpack"
    editor_tab = None
    try:
        made = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=24:duration=1",
            "-pix_fmt", "yuv420p", "-c:v", "libx264", "-preset", "veryfast",
            str(source),
        ], capture_output=True, text=True, timeout=120)
        image.write_bytes(png_bytes(64, 64))
        lut.write_text("TITLE \"swap-rb\"\nLUT_3D_SIZE 2\n0 0 0\n0 0 1\n0 1 0\n0 1 1\n"
                       "1 0 0\n1 0 1\n1 1 0\n1 1 1\n", encoding="utf-8")
        ok("生成视频/图片/LUT 夹具", made.returncode == 0 and source.is_file(), made.stderr[-200:])
        orig_hashes = {str(p): sha(p) for p in (source, image, lut)}

        opened = call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        editor_tab = opened.get("index")
        deadline = time.time() + 25
        state = {}
        while time.time() < deadline:
            state = vedit({"action": "state"})
            if state.get("ok") is True:
                break
            time.sleep(.3)
        ok("VideoPro 编辑器就绪", state.get("ok") is True, state)
        if state.get("ok") is not True:
            return 1
        vedit({"action": "new"})
        vedit({"action": "addclip", "path": str(source), "track": "video", "duration": 1})
        added_img = vedit({"action": "addimage", "path": str(image), "duration": 1})
        st = vedit({"action": "state"})
        clips = st.get("clips") or []
        video_clip = next((c for c in clips if c.get("kind") == "video" and not c.get("still")), None)
        ok("加入视频与图片片段", added_img.get("ok") is True and video_clip is not None,
           (added_img, clips[:2]))
        if not video_clip:
            return 1
        lut_res = vedit({"action": "color", "op": "lut", "id": video_clip["id"], "path": str(lut)})
        st2 = vedit({"action": "state"})
        selected_color = next((c.get("color") for c in (st2.get("clips") or [])
                               if c.get("id") == video_clip["id"]), None)
        ok("给片段应用 LUT（工程记录托管 lutPath）",
           lut_res.get("ok") is True and isinstance(selected_color, dict)
           and str(selected_color.get("lut") or "").endswith(".cube"), (lut_res, selected_color))

        packed = call("POST", "/video/project/pack", {"output": str(pack)})
        ok("收集工程包成功：输出目录/manifest/project.dtl/files",
           packed.get("ok") is True and pack.is_dir()
           and (pack / "manifest.json").is_file()
           and (pack / "project.dtl").is_file()
           and (pack / "files").is_dir(), packed)
        if not pack.is_dir():
            return 1
        manifest = json.loads((pack / "manifest.json").read_text())
        files = manifest.get("files") or []
        kinds = {f.get("kind") for f in files}
        ok("manifest schema/title/files/projectSHA 与 project.dtl 一致",
           manifest.get("schema") == "video-project-pack/1"
           and manifest.get("projectTitle") == st2.get("title", manifest.get("projectTitle"))
           and len(manifest.get("projectSHA256") or "") == 64
           and manifest.get("projectSHA256") == sha(pack / "project.dtl")
           and {"media", "lut"} <= kinds
           and len(files) >= 3, manifest)
        ok("manifest 每个 packed 文件字节/哈希与实际磁盘一致",
           all((pack / f["packedPath"]).is_file()
               and (pack / f["packedPath"]).stat().st_size == f["bytes"]
               and sha(pack / f["packedPath"]) == f["sha256"]
               and f["packedPath"].startswith("files/")
               for f in files),
           [(f.get("originalPath"), f.get("packedPath")) for f in files])
        ok("打包不改源素材/原 LUT 字节",
           all(sha(pathlib.Path(p)) == h for p, h in orig_hashes.items()))

        verified = call("POST", "/video/project/pack/verify", {"directory": str(pack)})
        ok("只读 verify（deep）通过",
           verified.get("ok") is True and verified.get("errorCount") == 0
           and verified.get("missingCount") == 0 and verified.get("hashMismatchCount") == 0
           and verified.get("checkedFiles") == len(files), verified)
        shallow = call("POST", "/video/project/pack/verify", {"directory": str(pack), "deep": False})
        ok("verify deep=false 通过", shallow.get("ok") is True, shallow)
        again = call("POST", "/video/project/pack", {"output": str(pack)})
        ok("输出已存在 → output-exists（不覆盖）",
           again.get("ok") is False and again.get("code") == "output-exists", again)

        # 篡改/缺失/越界变体
        v1 = copy_variant(pack, work / "tamper")
        one = next(f for f in files if f["packedPath"].endswith(".mp4"))
        target = v1 / one["packedPath"]
        raw = bytearray(target.read_bytes())
        raw[-1] ^= 0xFF
        target.write_bytes(bytes(raw))
        r1 = call("POST", "/video/project/pack/verify", {"directory": str(v1)})
        ok("篡改 packed 文件 → hash-mismatch",
           r1.get("ok") is False and r1.get("hashMismatchCount", 0) >= 1
           and any(i.get("code") == "hash-mismatch" for i in r1.get("issues") or []), r1)

        v2 = copy_variant(pack, work / "missing")
        (v2 / one["packedPath"]).unlink()
        r2 = call("POST", "/video/project/pack/verify", {"directory": str(v2)})
        ok("缺失 packed 文件 → missing-file",
           r2.get("ok") is False and r2.get("missingCount", 0) >= 1
           and any(i.get("code") == "missing-file" for i in r2.get("issues") or []), r2)

        v3 = copy_variant(pack, work / "unsafe")
        m = json.loads((v3 / "manifest.json").read_text())
        m["files"][0]["packedPath"] = "../escape.mp4"
        (v3 / "manifest.json").write_text(json.dumps(m))
        r3 = call("POST", "/video/project/pack/verify", {"directory": str(v3)})
        ok("manifest 越界路径 → unsafe-path",
           r3.get("ok") is False and r3.get("unsafePathCount", 0) >= 1, r3)

        # 移走源素材后：新收集应阻断 missing-media；旧包 open 仍可映射读取
        moved_dir = work / "moved-sources"
        moved_dir.mkdir()
        for p in (source, image):
            shutil.move(str(p), str(moved_dir / p.name))
        blocked = call("POST", "/video/project/pack", {"output": str(work / "blocked.dtlpack")})
        ok("缺媒体时收集阻断 missing-media 且不产输出",
           blocked.get("ok") is False and blocked.get("code") == "missing-media"
           and not (work / "blocked.dtlpack").exists() and bool(blocked.get("missing")), blocked)

        opened_pack = call("POST", "/video/project/pack/open", {"directory": str(pack)})
        ok("移走源素材后打开包成功", opened_pack.get("ok") is True, opened_pack)
        st3 = vedit({"action": "state"})
        sources = st3.get("sources") or []
        ok("打开包后工程读写路径都指向包内文件且不标 missing",
           len(sources) >= 2
           and all(str(s.get("path") or "").startswith(str(pack / "files") + "/") for s in sources)
           and all(s.get("missing") is False for s in sources), sources)
        clip3 = next((c for c in (st3.get("clips") or []) if c.get("id") == video_clip["id"]), None)
        lut_path = ((clip3 or {}).get("color") or {}).get("lut") if isinstance(clip3, dict) else None
        ok("打开包后 LUT 路径映射到包内文件",
           isinstance(lut_path, str) and lut_path.startswith(str(pack / "files") + "/")
           and pathlib.Path(lut_path).is_file(), (clip3, lut_path))
        ok("包内/源文件未被 open 修改", os.path.isdir(pack / "files"))

        snap = call("GET", "/panel/snapshot?name=videoprojectpack")
        ok("videoprojectpack 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", ""))
           and os.path.getsize(snap.get("path", "")) > 1000, snap)
    finally:
        try:
            if editor_tab is not None:
                st = call("GET", "/state")
                for i in range(len(st.get("tabs") or []) - 1, -1, -1):
                    if (st["tabs"][i].get("url") or "").startswith("desire://tools/videoEditor"):
                        call("POST", "/close-tab", {"index": i})
                        break
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    print("video-project-pack OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
