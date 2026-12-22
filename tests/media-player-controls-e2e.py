#!/usr/bin/env python3
"""本地播放器悬浮控制条 / 自动隐藏 / 捏合缩放 E2E（DEBUG 自检钩子）。

自起一个全新封闭实例（后台，不占前台；`--arg --media-selftest`）并用 ffmpeg
生成本地测试视频，经桥 `/navigate` 打开。MediaViewerView 的 DEBUG 自检依次验证：

① 播放 3 秒无操作自动隐藏控制条；② userActivity（鼠标移动/键盘同一入口）唤回；
③ 拖动锚点变化并持久化到隔离偏好，复位回底部中央；④ 捏合缩放 1.2× 窗口
frame 与纯几何预期逐值一致、HUD 显示 120% 并自动消失、回 0 还原；
⑤ 暂停保持显示、续播再次自动隐藏。结果写 `<dataDir>/Automation/media-selftest.json`。

自起实例（`instance: self`）：不要和别的实例批跑并发。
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
RESULT_NAME = "media-selftest.json"


def http_json(method, url, body=None, timeout=30):
    data = None
    headers = {}
    if body is not None:
        data = json.dumps(body).encode()
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def bridge(method, path, body=None, timeout=30):
    return http_json(method, BRIDGE + path, body, timeout)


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


def launch_with_selftest():
    out = subprocess.run(
        [str(ROOT / "tools/launch-hermetic.sh"), "--fresh", "--arg", "--media-selftest"],
        capture_output=True, text=True, check=True).stdout
    data_dir = None
    for line in out.splitlines():
        if line.startswith("dataDir:"):
            data_dir = line.split(":", 1)[1].strip()
    if not data_dir:
        raise RuntimeError(f"cannot parse dataDir from launcher output: {out}")
    wait_bridge(data_dir)
    return data_dir


def make_video(path):
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        return False
    subprocess.run([
        ffmpeg, "-y", "-loglevel", "error",
        "-f", "lavfi", "-i", "testsrc2=size=480x270:rate=24",
        "-t", "24", "-c:v", "libx264", "-pix_fmt", "yuv420p",
        "-preset", "ultrafast", "-crf", "34", str(path),
    ], check=True, timeout=90)
    return path.is_file() and path.stat().st_size > 0


def wait_result(path, timeout=35):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if path.is_file():
            try:
                raw = path.read_text()
                data = json.loads(raw)
                if isinstance(data, dict) and ("ok" in data):
                    return data
            except Exception:  # noqa: BLE001
                pass
        time.sleep(0.4)
    return None


def main():
    keep = "--keep" in sys.argv
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-media-controls-"))
    video = work / "probe.mp4"
    data_dir = None
    checks = []

    def check(name, condition, detail=""):
        checks.append((name, bool(condition)))
        print(("✓ " if condition else "✗ ") + name
              + (f"  {detail}" if detail and not condition else ""))

    try:
        if not make_video(video):
            print("ffmpeg 不可用：跳过本地播放器控制 E2E")
            return 3

        data_dir = launch_with_selftest()
        state = bridge("GET", "/state")
        startup = state.get("startup") or {}
        check("封闭实例四项齐全",
              startup.get("dataDir") == data_dir
              and startup.get("prefs") == "isolated"
              and startup.get("secrets") == "file"
              and startup.get("windowFrames") == "blocked",
              str(startup))

        # 同一路径发两次：首个导航在首屏挂载极早期偶发不触发布尔刷新（既有 Tab
        # 选择性转发路径）；第二次保证 MediaViewerView 出现并启动 DEBUG 自检。
        time.sleep(1.0)
        for _ in range(2):
            bridge("POST", "/navigate", {"url": str(video)})
            time.sleep(0.8)

        result = wait_result(pathlib.Path(data_dir) / "Automation" / RESULT_NAME, timeout=35)
        check("自检产出结果且视频在播放",
              isinstance(result, dict) and result.get("ok") is True
              and result.get("playing") is True,
              str(result))
        if not isinstance(result, dict):
            return 1

        check("播放 3 秒后控制条自动隐藏", result.get("autoHidden") is True, str(result))
        check("用户活动唤回控制条", result.get("wakeShown") is True, str(result))
        check("拖动后锚点上移并持久化",
              result.get("anchorPersisted") is True
              and result.get("anchorMoved") not in (None, "0.5,1.0")
              and float(result.get("anchorMovedY", 1)) < 0.98,
              str({k: result.get(k) for k in ("anchorBefore", "anchorMoved", "anchorMovedY")}))
        check("双击/复位回到底部中央并持久化",
              result.get("anchorReset") is True, str(result))
        check("捏合 1.2× 窗口放大且与几何预期逐值一致",
              result.get("pinchEnlarged") is True
              and result.get("pinchActual") == result.get("pinchExpected"),
              str({k: result.get(k) for k in ("pinchExpected", "pinchActual")}))
        check("捏合 HUD 显示 120% 并在结束后消失",
              result.get("pinchHud") == 120 and result.get("hudCleared") is True,
              str({k: result.get(k) for k in ("pinchHud", "hudCleared")}))
        check("捏合回 0 还原窗口尺寸",
              result.get("pinchRestored") is True, str(result))
        check("暂停时控制条保持显示",
              result.get("paused") is True and result.get("pausedStaysVisible") is True,
              str({k: result.get(k) for k in ("paused", "pausedStaysVisible")}))
        check("续播后再次自动隐藏",
              result.get("resumeAutoHidden") is True, str(result))
        return 0
    finally:
        if data_dir:
            try:
                quit_app()
            except Exception:  # noqa: BLE001
                pass
        for _ in range(2):
            subprocess.run(["defaults", "delete", ISOLATED_PREFS],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if data_dir and not keep:
            shutil.rmtree(data_dir, ignore_errors=True)
        if not keep:
            shutil.rmtree(work, ignore_errors=True)
        else:
            if data_dir:
                print(f"kept data dir: {data_dir}")
            print(f"kept fixture dir: {work}")
        failed = [name for name, ok in checks if not ok]
        if len(checks) > 1:
            print(f"\n本地播放器悬浮控制 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
            for name in failed:
                print(f"  ✗ {name}")
        if failed:
            sys.exit(1)


if __name__ == "__main__":
    sys.exit(main())
