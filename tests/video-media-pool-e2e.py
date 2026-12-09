#!/usr/bin/env python3
"""VideoPro 素材池持久化 E2E（v0.9.9 ⑤-1）：sources 随 .dtl 保存/恢复，
未上时间线素材保留，缺失文件标 Missing，Relink 恢复引用。

前置：封闭实例 + ffmpeg。
用法：python3 tests/video-media-pool-e2e.py
（或 bash tests/run-targeted.sh video-media-pool）
"""

import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []
TMP = pathlib.Path(tempfile.mkdtemp(prefix="video-pool-e2e-"))


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def edit(**kwargs):
    return call("POST", "/video/edit", kwargs)


def state():
    return call("GET", "/video/state")


def wait_until(fn, timeout=20):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            value = fn()
            if value:
                return value
        except Exception:
            pass
        time.sleep(0.2)
    return None


def ensure_editor():
    st = call("GET", "/state")
    index = next((t.get("index") for t in st.get("tabs", [])
                  if "videoeditor" in (t.get("url") or "").lower()), None)
    if index is None:
        call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
    else:
        call("POST", "/command", {"name": "selectTab", "index": index})
    deadline = time.time() + 20
    while time.time() < deadline:
        st = call("GET", "/state")
        for tab in st.get("tabs", []):
            if "videoeditor" in (tab.get("url") or "").lower():
                return tab.get("index")
        time.sleep(0.3)
    return None


def make_video(path: pathlib.Path, color: str):
    subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi",
                    "-i", f"color=c={color}:s=160x90:d=1:r=12",
                    "-c:v", "libx264", "-pix_fmt", "yuv420p", "-y", str(path)],
                   check=True)


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    try:
        a = TMP / "pool-a.mp4"
        b = TMP / "pool-b.mp4"
        c = TMP / "pool-c.mp4"
        b2 = TMP / "pool-b-relinked.mp4"
        for path, color in ((a, "red"), (b, "green"), (c, "blue")):
            make_video(path, color)
        b2.write_bytes(b.read_bytes())
        ok("VideoPro 编辑器就绪", ensure_editor() is not None)

        edit(action="new")
        edit(action="addmedia", paths=[str(a), str(b), str(c)])
        ok("媒体池加入 3 项",
           bool(wait_until(lambda: (lambda s: s if len(s.get("sources") or []) == 3 else None)(
               state()))), state().get("sources"))
        ok("素材元数据探测完成",
           bool(wait_until(lambda: all(s.get("duration", 0) > 0
                                       for s in (state().get("sources") or [])))),
           state().get("sources"))
        edit(action="addclip", path=str(b), at=0, duration=1)
        project = TMP / "pool.dtl"
        edit(action="save", path=str(project))
        ok("工程已保存", project.is_file(), str(project))

        edit(action="new")
        ok("新建工程清空媒体池", not (state().get("sources") or []), state())
        loaded = edit(action="load", path=str(project))
        rows = wait_until(lambda: (lambda s: s.get("sources")
                                   if len(s.get("sources") or []) == 3 else None)(state()))
        ok("重开工程恢复媒体池（含未上时间线素材）",
           loaded.get("ok") is True and bool(rows)
           and any(r.get("name") == c.name for r in rows)
           and all(r.get("duration", 0) > 0 for r in rows), rows)

        # 删除 b 后重开：缺失标记出现，但引用不丢。
        b.unlink()
        edit(action="load", path=str(project))
        missing = wait_until(lambda: next(
            (s for s in (state().get("sources") or []) if s.get("name") == b.name
             and s.get("missing") is True), None))
        ok("缺失素材标 Missing", missing is not None, state().get("sources"))

        relinked = edit(action="relink", **{"from": str(b), "to": str(b2)})
        source = wait_until(lambda: next(
            (s for s in (state().get("sources") or []) if s.get("name") == b2.name
             and s.get("missing") is False), None))
        ok("Relink 恢复素材", relinked.get("ok") is True and source is not None, relinked)
    finally:
        shutil.rmtree(TMP, ignore_errors=True)

    failed = [name for name, good in checks if not good]
    print(f"\nVideoPro 素材池 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
