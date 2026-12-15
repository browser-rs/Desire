#!/usr/bin/env python3
r"""ImagePro 批量 EXIF / 隐私清理 E2E（v0.9.28 ⑥-1）。

Swift exifprobe 生成含 GPS/Artist/Copyright/Title/Description/Keywords 的 JPEG 与
无 GPS PNG；桥 POST /image/batch-exif 验证：
- clearGPS：源文件字节不变、输出无 GPS、其他字段保留、像素/尺寸/格式不变、manifest；
- clearAll：清空字段/IPTC/XMP/GPS 且忽略字段、manifest cleared=all；
- 字段写入：title/artist/copyright/description/keywords 读回匹配、GPS 保留；
- 混合文件夹递归：跳过输出目录、GIF skipped、损坏 JPEG failures、重名 -2 不覆盖旧输出；
- 校验：输出指向源目录/无操作/limit 越界/超 200 文件/空文件夹/缺文件夹均不创建输出；
- imagebatchexif 离屏快照。

用法：python3 tests/image-batch-exif-e2e.py（bash tests/run-targeted.sh image-batch-exif）
前置：封闭实例（run-targeted 起）。不占前台。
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
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parents[1]
BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
GIF = (b"GIF89a\x01\x00\x01\x00\x80\x00\x00\x00\x00\x00\xff\xff\xff"
       b"!\xf9\x04\x01\x00\x00\x00\x00,\x00\x00\x00\x00\x01\x00\x01\x00"
       b"\x00\x02\x02D\x01\x00;")


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=180):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def batch(body):
    return call("POST", "/image/batch-exif", body)


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-batch-exif-"))
    probe_bin = work / "exifprobe"
    compile_proc = subprocess.run(
        ["xcrun", "swiftc", "-O", str(ROOT / "tests/tools/exifprobe.swift"),
         "-o", str(probe_bin)],
        capture_output=True, text=True, timeout=120)
    if compile_proc.returncode != 0 or not probe_bin.is_file():
        print("✗ 编译 exifprobe 失败:", compile_proc.stderr[-500:])
        shutil.rmtree(work, ignore_errors=True)
        return 2

    def make(path, uti, variant):
        result = subprocess.run([str(probe_bin), "make", str(path), uti, variant],
                                capture_output=True, text=True, timeout=30)
        if result.returncode != 0:
            raise RuntimeError(result.stderr[-300:])
        return json.loads(result.stdout or "{}")

    def probe(path):
        result = subprocess.run([str(probe_bin), "probe", str(path)],
                                capture_output=True, text=True, timeout=30)
        return json.loads(result.stdout or "{}")

    def pixel_diff(a, b):
        result = subprocess.run([str(probe_bin), "diff", str(a), str(b)],
                                capture_output=True, text=True, timeout=30)
        return json.loads(result.stdout or "{}")

    try:
        # ---- 1) clearGPS ----
        gps_dir = work / "gps"
        gps_dir.mkdir(parents=True)
        gps_src = gps_dir / "a.jpg"
        make(gps_src, "public.jpeg", "full")
        gps_src_bytes = gps_src.read_bytes()
        gps_src_probe = probe(gps_src)
        gps_res = batch({"folder": str(gps_dir), "clearGPS": True})
        gps_out = gps_dir / "MetadataCleaned" / "a.jpg"
        gps_manifest_path = pathlib.Path(gps_res.get("manifestPath") or "")
        gps_manifest = (json.loads(gps_manifest_path.read_text())
                        if gps_manifest_path.is_file() else {})
        gps_out_probe = probe(gps_out) if gps_out.is_file() else {}
        ok("clearGPS 响应/默认输出目录/manifest（processed=1, skipped=0, failed=0）",
           gps_res.get("ok") is True
           and gps_res.get("output") == str(gps_dir / "MetadataCleaned")
           and gps_res.get("processed") == 1 and gps_res.get("total") == 1
           and gps_res.get("skipped") == 0 and gps_res.get("failed") == 0
           and gps_res.get("cleared") == ["gps"]
           and gps_manifest_path.is_file() and gps_out.is_file()
           and gps_manifest.get("version") == 1,
           gps_res)
        ok("clearGPS：源文件字节完全不变",
           gps_src.read_bytes() == gps_src_bytes, len(gps_src_bytes))
        ok("clearGPS：输出去 GPS 且保留 Artist/Title/Copyright/Description/Keywords",
           gps_src_probe.get("hasGps") is True
           and gps_out_probe.get("hasGps") is False
           and gps_out_probe.get("artist") == "Original Artist"
           and gps_out_probe.get("title") == "Original Title"
           and gps_out_probe.get("copyright") == "(c) Fixture"
           and gps_out_probe.get("description") == "Original Description"
           and gps_out_probe.get("keywords") == ["alpha", "beta"],
           gps_out_probe)
        gps_pixel_diff = pixel_diff(gps_src, gps_out) if gps_out.is_file() else {}
        ok("clearGPS：尺寸/格式不变，解码像素近似一致（JPEG 均值差 ≤3/255）",
           gps_out_probe.get("width") == gps_src_probe.get("width")
           and gps_out_probe.get("height") == gps_src_probe.get("height")
           and gps_out_probe.get("format") == gps_src_probe.get("format")
           and gps_pixel_diff.get("sameSize") is True
           and (gps_pixel_diff.get("meanAbsDiff") or 99) <= 3.0,
           gps_pixel_diff)

        # ---- 2) clearAll（忽略字段） ----
        all_dir = work / "all"
        all_dir.mkdir(parents=True)
        all_src = all_dir / "a.jpg"
        make(all_src, "public.jpeg", "full")
        all_src_bytes = all_src.read_bytes()
        all_src_probe = probe(all_src)
        all_res = batch({"folder": str(all_dir), "clearAll": True,
                         "title": "ignored", "artist": "ignored"})
        all_out = all_dir / "MetadataCleaned" / "a.jpg"
        all_out_probe = probe(all_out) if all_out.is_file() else {}
        all_manifest_path = pathlib.Path(all_res.get("manifestPath") or "")
        all_manifest = (json.loads(all_manifest_path.read_text())
                        if all_manifest_path.is_file() else {})
        ok("clearAll：清空 GPS/字段/IPTC/XMP 且忽略传入字段",
           all_res.get("ok") is True
           and all_res.get("cleared") == ["all"]
           and all_res.get("fieldsApplied") == []
           and all_manifest.get("fieldsApplied") == []
           and all_manifest.get("cleared") == ["all"]
           and all_out_probe.get("hasGps") is False
           and not all_out_probe.get("title")
           and not all_out_probe.get("artist")
           and not all_out_probe.get("copyright")
           and not all_out_probe.get("description")
           and all_out_probe.get("keywords") == []
           and all_out_probe.get("hasIptc") is False
           and all_out_probe.get("hasXmp") is False,
           all_out_probe)
        all_pixel_diff = pixel_diff(all_src, all_out) if all_out.is_file() else {}
        ok("clearAll：源文件不变且像素/尺寸/格式保持（均值差 ≤3/255）",
           all_src.read_bytes() == all_src_bytes
           and all_pixel_diff.get("sameSize") is True
           and (all_pixel_diff.get("meanAbsDiff") or 99) <= 3.0
           and all_out_probe.get("width") == all_src_probe.get("width")
           and all_out_probe.get("height") == all_src_probe.get("height")
           and all_out_probe.get("format") == all_src_probe.get("format"),
           (all_out_probe, all_pixel_diff))

        # ---- 3) 字段写入 ----
        fields_dir = work / "fields"
        fields_dir.mkdir(parents=True)
        fields_src = fields_dir / "a.jpg"
        make(fields_src, "public.jpeg", "full")
        fields_src_bytes = fields_src.read_bytes()
        fields_res = batch({
            "folder": str(fields_dir),
            "title": "New Title", "artist": "New Artist",
            "copyright": "New Copyright", "description": "New Description",
            "keywords": " one, two，one ",
        })
        fields_out = fields_dir / "MetadataCleaned" / "a.jpg"
        fields_out_probe = probe(fields_out) if fields_out.is_file() else {}
        fields_manifest_path = pathlib.Path(fields_res.get("manifestPath") or "")
        fields_manifest = (json.loads(fields_manifest_path.read_text())
                           if fields_manifest_path.is_file() else {})
        ok("字段写入：title/artist/copyright/description/keywords 读回匹配",
           fields_res.get("ok") is True
           and fields_out_probe.get("title") == "New Title"
           and fields_out_probe.get("artist") == "New Artist"
           and fields_out_probe.get("copyright") == "New Copyright"
           and fields_out_probe.get("description") == "New Description"
           and fields_out_probe.get("keywords") == ["one", "two"],
           fields_out_probe)
        fields_pixel_diff = pixel_diff(fields_src, fields_out) if fields_out.is_file() else {}
        ok("字段写入：保留原 GPS/像素、源文件不变、manifest fieldsApplied 完整",
           fields_res.get("cleared") == []
           and fields_out_probe.get("hasGps") is True
           and fields_pixel_diff.get("sameSize") is True
           and (fields_pixel_diff.get("meanAbsDiff") or 99) <= 3.0
           and fields_src.read_bytes() == fields_src_bytes
           and fields_manifest.get("fieldsApplied")
               == ["title", "artist", "copyright", "description", "keywords"]
           and fields_manifest.get("cleared") == [],
           (fields_manifest, fields_pixel_diff))

        # ---- 4) 混合递归目录：跳过输出目录 + 重名 + skipped + failure ----
        mixed = work / "mixed"
        (mixed / "sub").mkdir(parents=True)
        mixed_a = mixed / "a.jpg"
        mixed_b = mixed / "b.png"
        mixed_c = mixed / "sub" / "c.jpg"
        mixed_bad = mixed / "bad.jpg"
        mixed_gif = mixed / "anim.gif"
        make(mixed_a, "public.jpeg", "full")
        make(mixed_b, "public.png", "plain")
        make(mixed_c, "public.jpeg", "full")
        mixed_bad.write_bytes(b"this is not a jpeg")
        mixed_gif.write_bytes(GIF)
        existing_dir = mixed / "MetadataCleaned"
        existing_dir.mkdir()
        existing_conflict = existing_dir / "a.jpg"
        existing_conflict.write_bytes(b"EXISTING")
        existing_old = existing_dir / "old.jpg"
        existing_old.write_bytes(b"OLD")
        source_bytes = {p: p.read_bytes() for p in (mixed_a, mixed_b, mixed_c)}
        pixels = {p: probe(p).get("pixels") for p in (mixed_a, mixed_b, mixed_c)}
        mixed_res = batch({"folder": str(mixed), "recursive": True,
                           "clearGPS": True})
        mixed_manifest_path = pathlib.Path(mixed_res.get("manifestPath") or "")
        mixed_manifest = (json.loads(mixed_manifest_path.read_text())
                          if mixed_manifest_path.is_file() else {})
        out_a = existing_dir / "a-2.jpg"
        out_b = existing_dir / "b.png"
        out_c = existing_dir / "c.jpg"
        ok("混合递归：跳过输出目录（不重扫 old.jpg），GIF skipped、损坏 JPEG failed",
           mixed_res.get("ok") is True
           and mixed_res.get("processed") == 3 and mixed_res.get("total") == 4
           and mixed_res.get("skipped") == 1 and mixed_res.get("failed") == 1
           and mixed_manifest.get("total") == 4
           and mixed_manifest.get("processed") == 3
           and any(str(x).endswith("anim.gif") for x in mixed_manifest.get("skipped") or [])
           and any(str(f.get("source", "")).endswith("bad.jpg")
                   for f in mixed_manifest.get("failures") or []),
           (mixed_res, mixed_manifest))
        ok("混合递归：重名输出追加 -2，不覆盖已有输出与旧文件，坏文件不留半成品",
           out_a.is_file() and out_b.is_file() and out_c.is_file()
           and existing_conflict.read_bytes() == b"EXISTING"
           and existing_old.read_bytes() == b"OLD"
           and not (existing_dir / "bad.jpg").exists()
           and any(f.get("renamed") is True and f.get("output") == str(out_a)
                   for f in mixed_manifest.get("files") or []),
           mixed_res.get("files"))
        mixed_diff_a = pixel_diff(mixed_a, out_a) if out_a.is_file() else {}
        mixed_diff_c = pixel_diff(mixed_c, out_c) if out_c.is_file() else {}
        ok("混合递归：输出已清 GPS 且像素一致/近似，源文件字节未变",
           probe(out_a).get("hasGps") is False
           and probe(out_c).get("hasGps") is False
           and mixed_diff_a.get("sameSize") is True
           and (mixed_diff_a.get("meanAbsDiff") or 99) <= 3.0
           and mixed_diff_c.get("sameSize") is True
           and (mixed_diff_c.get("meanAbsDiff") or 99) <= 3.0
           and probe(out_b).get("pixels") == pixels[mixed_b]
           and all(p.read_bytes() == b for p, b in source_bytes.items()),
           {"a": mixed_diff_a, "c": mixed_diff_c, "b": probe(out_b)})

        # ---- 5) 校验失败不创建输出/不改源 ----
        valid = work / "valid"
        valid.mkdir()
        valid_src = valid / "a.jpg"
        make(valid_src, "public.jpeg", "full")
        valid_bytes = valid_src.read_bytes()
        same_out = batch({"folder": str(valid), "output": str(valid), "clearGPS": True})
        no_op = batch({"folder": str(valid)})
        bad_limit = batch({"folder": str(valid), "limit": 201, "clearGPS": True})
        missing_folder = batch({"folder": str(work / "does-not-exist"), "clearGPS": True})
        empty_dir = work / "empty"
        empty_dir.mkdir()
        empty = batch({"folder": str(empty_dir), "clearGPS": True})
        over_dir = work / "over200"
        over_dir.mkdir()
        for index in range(201):
            (over_dir / f"img{index:03d}.jpg").write_bytes(b"x")
        over = batch({"folder": str(over_dir), "clearGPS": True})
        ok("校验：输出=源目录/无操作/limit=201/缺文件夹/空目录/超 200 文件均拒绝且不创建输出",
           same_out.get("ok") is False and "new directory" in str(same_out.get("error", ""))
           and no_op.get("ok") is False and "no metadata operation" in str(no_op.get("error", ""))
           and bad_limit.get("ok") is False and "limit" in str(bad_limit.get("error", "")).lower()
           and missing_folder.get("ok") is False
           and "does not exist" in str(missing_folder.get("error", ""))
           and empty.get("ok") is False
           and "no supported" in str(empty.get("error", ""))
           and over.get("ok") is False and "too many" in str(over.get("error", "")).lower()
           and not (valid / "MetadataCleaned").exists()
           and not (empty_dir / "MetadataCleaned").exists()
           and not (over_dir / "MetadataCleaned").exists()
           and valid_src.read_bytes() == valid_bytes,
           (same_out, no_op, bad_limit, missing_folder, empty, over))

        shot = call("GET", "/panel/snapshot?name=imagebatchexif", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("imagebatchexif 离屏快照可拍",
           shot_path.is_file() and shot_path.stat().st_size > 1000,
           {k: v for k, v in shot.items() if k != "path"})
    finally:
        shutil.rmtree(work, ignore_errors=True)
    failed = [label for label, good in checks if not good]
    print(f"\n批量 EXIF / 隐私清理 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
