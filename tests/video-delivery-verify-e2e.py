#!/usr/bin/env python3
"""渠道交付包完整性校验 E2E（v0.9.37 V-09）。

覆盖：真实 channelExport 包 verify 通过；同字节篡改 → hash-mismatch；删除封面 →
missing-file；sidecar 篡改 → hash-mismatch；越界路径 → unsafe-path；状态未完成 →
manifest-not-done；deep=false；非法目录/缺 manifest/坏 manifest；验证只读；快照。
用法：python3 tests/video-delivery-verify-e2e.py（run-targeted video-delivery-verify）
前置：封闭实例 + ffmpeg/ffprobe。不占前台、不联网。
"""
import hashlib
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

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


def vedit(body, timeout=300):
    return call("POST", "/video/edit", body, timeout=timeout)


def tree_hash(root):
    root = pathlib.Path(root)
    items = []
    for p in sorted(root.rglob("*")):
        if p.is_file():
            h = hashlib.sha256(p.read_bytes()).hexdigest()
            items.append(f"{p.relative_to(root)}:{h}")
    return "|".join(items)


def codes(result):
    return {issue.get("code") for issue in result.get("issues") or []}


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-v09-verify-"))
    source = work / "src.mp4"
    out_dir = work / "out"
    out_dir.mkdir()
    editor_tab = None
    try:
        made = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=size=640x360:rate=24:duration=2",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=2",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-preset", "veryfast",
            "-c:a", "aac", "-shortest", str(source),
        ], capture_output=True, text=True, timeout=120)
        ok("生成 2s 测试源", source.is_file(), made.stderr[-200:])
        opened = call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        editor_tab = opened.get("index")
        deadline = time.time() + 25
        state = {}
        while time.time() < deadline:
            state = vedit({"action": "state"}, timeout=60)
            if state.get("ok") is True:
                break
            time.sleep(.3)
        ok("VideoPro 编辑器就绪", state.get("ok") is True, state)
        vedit({"action": "new"})
        vedit({"action": "addclip", "path": str(source), "track": "video", "duration": 2})
        vedit({"action": "addclip", "path": str(source), "track": "audio", "duration": 2})
        # 等异步媒体探测/来源清单同步完成，避免导出过程中工程来源时间戳变化
        # 被合法标记为 project-changed-during-run（那是另一个测试场景）。
        probe_deadline = time.time() + 12
        while time.time() < probe_deadline:
            st = vedit({"action": "state"}, timeout=60)
            hit = next((item for item in st.get("sources") or []
                        if item.get("path") == str(source)), None)
            if hit and hit.get("width", 0) > 0:
                break
            time.sleep(.2)
        time.sleep(.4)
        srt = work / "zh.srt"
        srt.write_text("1\n00:00:00,000 --> 00:00:01,000\n你好，世界。\n", encoding="utf-8")
        vedit({"action": "addsubtitles", "path": str(srt)})
        vedit({"action": "marker", "op": "add", "at": 0.5, "name": "Intro"})
        exported = vedit({
            "action": "channelExport", "directory": str(out_dir),
            "channels": ["x"], "covers": True,
            "subtitles": {"format": "srt", "tracks": "all"},
            "chapters": True,
        }, timeout=300)
        folder = pathlib.Path(exported.get("folderPath") or "")
        ok("生成真实渠道交付包", exported.get("ok") is True and (folder / "manifest.json").is_file(),
           exported)
        if not (folder / "manifest.json").is_file():
            return 1
        manifest = json.loads((folder / "manifest.json").read_text())
        before_tree = tree_hash(folder)
        good = call("POST", "/video/channel-export/verify",
                    {"directory": str(folder), "deep": True})
        ok("完整包 deep 校验通过：状态/文件/字节/哈希全一致",
           good.get("ok") is True and good.get("deep") is True
           and good.get("checkedFiles", 0) >= 4
           and good.get("errorCount") == 0
           and good.get("missingCount") == 0
           and good.get("hashMismatchCount") == 0
           and good.get("issues") == []
           and tree_hash(folder) == before_tree, good)
        expected_paths = set()
        for record in manifest.get("records") or []:
            expected_paths.add(record.get("file"))
            for cover in record.get("coverFiles") or []:
                expected_paths.add(cover.get("path"))
        for sidecar in manifest.get("sidecars") or []:
            if sidecar.get("status") != "skipped":
                expected_paths.add(sidecar.get("file"))
        expected_paths.discard(None)
        ok("deep 校验文件数与 manifest 引用文件一致",
           good.get("checkedFiles") == len(expected_paths), (good.get("checkedFiles"), expected_paths))

        # 同字节篡改 channel mp4
        tamper_dir = work / "tampered"
        shutil.copytree(folder, tamper_dir)
        record_file = (manifest.get("records") or [{}])[0].get("file")
        channel_path = tamper_dir / record_file
        raw = bytearray(channel_path.read_bytes())
        raw[-1] ^= 0xFF
        channel_path.write_bytes(bytes(raw))
        tampered = call("POST", "/video/channel-export/verify",
                        {"directory": str(tamper_dir), "deep": True})
        ok("同字节篡改 channel → hash-mismatch",
           tampered.get("ok") is False and tampered.get("hashMismatchCount") == 1
           and "hash-mismatch" in codes(tampered), tampered)
        shallow = call("POST", "/video/channel-export/verify",
                       {"directory": str(tamper_dir), "deep": False})
        ok("deep=false 只查存在/字节/状态 → 同字节篡改通过",
           shallow.get("ok") is True and shallow.get("deep") is False
           and shallow.get("hashMismatchCount") == 0, shallow)

        # 删除封面 → missing
        missing_dir = work / "missing"
        shutil.copytree(folder, missing_dir)
        cover_rel = ((manifest.get("records") or [{}])[0].get("coverFiles") or [{}])[0].get("path")
        (missing_dir / cover_rel).unlink()
        missing = call("POST", "/video/channel-export/verify",
                       {"directory": str(missing_dir), "deep": True})
        ok("删除封面 → missing-file",
           missing.get("ok") is False and missing.get("missingCount") == 1
           and "missing-file" in codes(missing), missing)
        missing_shallow = call("POST", "/video/channel-export/verify",
                               {"directory": str(missing_dir), "deep": False})
        ok("deep=false 仍报告缺失文件",
           missing_shallow.get("ok") is False and missing_shallow.get("deep") is False
           and missing_shallow.get("missingCount") == 1
           and "missing-file" in codes(missing_shallow), missing_shallow)

        # 篡改 sidecar → hash mismatch
        side_dir = work / "sidecar"
        shutil.copytree(folder, side_dir)
        side_rel = (manifest.get("sidecars") or [{}])[0].get("file")
        sp = side_dir / side_rel
        content = sp.read_bytes()
        sp.write_bytes(content[:-1] + (b"X" if content[-1:] != b"X" else b"Y"))
        side = call("POST", "/video/channel-export/verify",
                    {"directory": str(side_dir), "deep": True})
        ok("篡改 sidecar → hash-mismatch",
           side.get("ok") is False and side.get("hashMismatchCount", 0) >= 1
           and "hash-mismatch" in codes(side), side)

        # 路径越界
        unsafe_dir = work / "unsafe"
        shutil.copytree(folder, unsafe_dir)
        m = json.loads((unsafe_dir / "manifest.json").read_text())
        m["records"][0]["coverFiles"][0]["path"] = "../escape.png"
        (unsafe_dir / "manifest.json").write_text(json.dumps(m))
        unsafe = call("POST", "/video/channel-export/verify",
                      {"directory": str(unsafe_dir), "deep": True})
        ok("manifest 越界路径 → unsafe-path",
           unsafe.get("ok") is False and unsafe.get("unsafePathCount") == 1
           and "unsafe-path" in codes(unsafe), unsafe)

        # manifest 非 done
        failed_dir = work / "failed"
        shutil.copytree(folder, failed_dir)
        m2 = json.loads((failed_dir / "manifest.json").read_text())
        m2["status"] = "failed"
        (failed_dir / "manifest.json").write_text(json.dumps(m2))
        failed_verify = call("POST", "/video/channel-export/verify",
                             {"directory": str(failed_dir), "deep": True})
        ok("manifest 状态 failed → manifest-not-done",
           failed_verify.get("ok") is False
           and "manifest-not-done" in codes(failed_verify), failed_verify)

        # 非法输入
        not_found = call("POST", "/video/channel-export/verify",
                         {"directory": str(work / "nope")})
        no_manifest = call("POST", "/video/channel-export/verify", {"directory": str(work)})
        bad_manifest_dir = work / "badmanifest"
        bad_manifest_dir.mkdir()
        (bad_manifest_dir / "manifest.json").write_text("{broken")
        bad_manifest = call("POST", "/video/channel-export/verify",
                            {"directory": str(bad_manifest_dir)})
        ok("不存在目录/缺 manifest/坏 manifest 返回稳定错误码",
           not_found.get("code") == "not-found"
           and no_manifest.get("code") == "manifest-not-found"
           and bad_manifest.get("code") == "manifest-invalid",
           (not_found, no_manifest, bad_manifest))

        snap = call("GET", "/panel/snapshot?name=videochannelverify")
        ok("videochannelverify 快照产出 PNG",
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
    return 0


if __name__ == "__main__":
    sys.exit(main())
