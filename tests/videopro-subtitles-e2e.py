#!/usr/bin/env python3
"""自动字幕 E2E（v0.8.95 件 4）。

封闭实例（后台）上：打开 VideoPro → mock 转写片段（固定 segments，不跑 Speech）
→ 字幕条落到时间线 → 导出 SRT 内容对得上；真转写路径在**语言包未安装**时
明确失败并说明原因（不弹 TCC、不替你下载）。

真引擎验证要等用户在系统弹窗里允许下载一次语言包后手动复跑：
  POST /videopro/transcribe {"path": "<视频>"} → GET /videopro/transcribe/status?id=…

用法：python3 tests/videopro-subtitles-e2e.py [--keep]
"""

import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[1]
BRIDGE = "http://127.0.0.1:8799"
ISOLATED_PREFS = "me.siwi.Desire.automation"


def http(method, url, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def bridge(method, path, body=None, timeout=60):
    return http(method, BRIDGE + path, body, timeout)


def wait_bridge(data_dir, timeout=60):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            state = bridge("GET", "/state", timeout=2)
            if (state.get("startup") or {}).get("dataDir") == data_dir:
                return state
        except Exception:  # noqa: BLE001
            pass
        time.sleep(0.4)
    raise RuntimeError(f"bridge did not come up for {data_dir}")


def wait_condition(label, fn, timeout=25, interval=0.4):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        last = fn()
        if last:
            return last
        time.sleep(interval)
    raise AssertionError(f"{label} timed out (last={last!r})")


def quit_app():
    try:
        bridge("POST", "/app/quit", {}, timeout=5)
    except Exception:  # noqa: BLE001
        pass
    deadline = time.time() + 20
    while time.time() < deadline:
        try:
            bridge("GET", "/state", timeout=1)
        except Exception:  # noqa: BLE001
            return
        time.sleep(0.3)


def main():
    keep = "--keep" in sys.argv
    checks = []

    def ok(name, condition, detail=""):
        checks.append((name, bool(condition)))
        print(("✓ " if condition else "✗ ") + name + (f"  {detail}" if detail and not condition else ""))

    out = subprocess.run([str(ROOT / "tools/launch-hermetic.sh"), "--fresh"],
                         capture_output=True, text=True, check=True).stdout
    data_dir = next(line.split(":", 1)[1].strip() for line in out.splitlines()
                    if line.startswith("dataDir:"))
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-subtitles-e2e-"))
    try:
        wait_bridge(data_dir)
        state = bridge("GET", "/state")
        startup = state.get("startup") or {}
        ok("封闭实例四项齐全",
           startup.get("dataDir") == data_dir and startup.get("prefs") == "isolated"
           and startup.get("secrets") == "file" and startup.get("windowFrames") == "blocked",
           str(startup))

        # 打开 VideoPro（内页经 /new-tab 路由）。
        bridge("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        wait_condition("编辑器就绪", lambda: (bridge("GET", "/video/state").get("clips") is not None)
                       or (bridge("GET", "/video/state").get("tracks") is not None), timeout=30)

        # mock 管线：固定转写片段 → 字幕条 → 时间线。
        mock = bridge("POST", "/videopro/transcribe/mock", {
            "segments": [
                {"start": 0.0, "end": 2.5, "text": "Hello world. This is Desire."},
                {"start": 3.0, "end": 6.0, "text": "Second segment."},
            ],
            "import": True,
        })
        cues = mock.get("cues") or []
        ok("mock 转写产出字幕条", len(cues) >= 3, str(mock)[:300])
        ok("字幕条导入时间线", (mock.get("imported") or 0) >= 3, str(mock)[:300])

        # 导出 SRT：内容与时间戳对得上。
        srt = work / "subtitles.srt"
        exported = bridge("POST", "/video/edit",
                          {"action": "exportsubtitles", "path": str(srt)})
        ok("导出 SRT 成功", srt.is_file() and srt.stat().st_size > 0, str(exported)[:300])
        text = srt.read_text(encoding="utf-8") if srt.is_file() else ""
        ok("SRT 含第一句", "Hello world." in text, text[:200])
        ok("SRT 含第二段", "Second segment." in text, text[:200])
        ok("SRT 时间戳格式", "-->" in text and "00:00:0" in text, text[:200])

        # 真转写：语言包未安装 → 明确失败（不弹 TCC、不自动下载）。
        dummy = work / "dummy.mp4"
        dummy.write_bytes(b"\x00" * 16)
        started = bridge("POST", "/videopro/transcribe", {"path": str(dummy)})
        job_id = started.get("id")
        ok("真转写任务已受理", bool(job_id), str(started))
        if job_id:
            final = wait_condition(
                "转写任务结束",
                lambda: (lambda s: s if s.get("state") in ("done", "failed") else None)(
                    bridge("GET", f"/videopro/transcribe/status?id={job_id}")), timeout=30)
            ok("语言包未安装时明确失败并说明原因",
               final.get("state") == "failed" and "language pack" in (final.get("error") or "").lower(),
               str(final))
        return 0
    finally:
        try:
            quit_app()
        except Exception:  # noqa: BLE001
            pass
        for _ in range(2):
            subprocess.run(["defaults", "delete", ISOLATED_PREFS],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if keep:
            print(f"kept data dir: {data_dir} work: {work}")
        else:
            shutil.rmtree(data_dir, ignore_errors=True)
            shutil.rmtree(work, ignore_errors=True)
        failed = [name for name, good in checks if not good]
        print(f"\n自动字幕 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
        for name in failed:
            print(f"  ✗ {name}")
        if failed:
            sys.exit(1)


if __name__ == "__main__":
    sys.exit(main())
