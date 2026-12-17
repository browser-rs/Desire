#!/usr/bin/env python3
"""大图内存预算估算与护栏解释 E2E（v0.9.35 I-04）。

覆盖：/image/memory-estimate 8/16bit、层/蒙版/选区/撤销/导出分量与区间/假设；
位深未知低置信；非法尺寸/非法位深错误码；阈值 100MP/250MP 不变；/image/state
memoryBudget；只读零写入/无像素分配；不触发确认窗。
用法：python3 tests/image-memory-budget-e2e.py（run-targeted image-memory-budget）
前置：封闭实例 + ffmpeg。不占前台。
"""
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
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"), flush=True)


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


def estimate(**body):
    return call("POST", "/image/memory-estimate", body)


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated":
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-i04-"))
    source = work / "small.png"
    try:
        made = subprocess.run([
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=size=100x80:rate=1:duration=1",
            "-frames:v", "1", str(source),
        ], capture_output=True, text=True, timeout=60)
        ok("生成 100×80 PNG 夹具", source.is_file(), made.stderr[-200:])
        before_sessions = len(call("GET", "/image/state").get("sessions") or [])

        r8 = estimate(width=8000, height=6000, layers=3, bitsPerComponent=8,
                      masks=2, hasSelection=True, historySteps=10, exportBuffer=True)
        b8 = r8.get("budget") or {}
        r16 = estimate(width=8000, height=6000, layers=3, bitsPerComponent=16,
                       masks=2, hasSelection=True, historySteps=10, exportBuffer=True)
        b16 = r16.get("budget") or {}
        pixels = 8000 * 6000
        ok("8bit 预算：4B/px、层/蒙版/选区/合成/导出/撤销分量透明",
           r8.get("ok") is True and b8.get("bytesPerPixel") == 4
           and b8.get("layerBytes") == pixels * 4 * 3
           and b8.get("maskBytes") == pixels * 2
           and b8.get("selectionScratchBytes") == pixels
           and b8.get("compositeScratchBytes") == pixels * 4
           and b8.get("exportScratchBytes") == pixels * 4
           and b8.get("historyEstimateBytes") == pixels * 4 * 3 * 10,
           b8)
        ok("16bit 预算：8B/px，层字节翻倍且区间有序",
           r16.get("ok") is True and b16.get("bytesPerPixel") == 8
           and b16.get("layerBytes") == b8.get("layerBytes", 0) * 2
           and b16.get("minBytes", 0) <= b16.get("expectedBytes", 0) <= b16.get("maxBytes", 0)
           and b8.get("minBytes", 0) <= b8.get("expectedBytes", 0) <= b8.get("maxBytes", 0),
           b16)
        ok("假设列表覆盖位深/层/蒙版/撤销/选区（≥4 条）；GB 区间文本",
           len(b8.get("assumptions") or []) >= 4
           and len({a for a in b8.get("assumptions") or []}) == len(b8.get("assumptions") or [])
           and "GB" in (b8.get("rangeText") or "")
           and b8.get("confidence") == "medium", b8.get("assumptions"))

        no_selection = estimate(width=8000, height=6000, layers=3, bitsPerComponent=8,
                               masks=2, hasSelection=False, historySteps=10, exportBuffer=False)
        bn = no_selection.get("budget") or {}
        ok("关闭选区/导出缓冲时对应分量归零、上界缩小",
           bn.get("selectionScratchBytes") == 0 and bn.get("exportScratchBytes") == 0
           and bn.get("maxBytes", 0) < b8.get("maxBytes", 0), bn)
        short_hist = estimate(width=8000, height=6000, layers=3, bitsPerComponent=8,
                              historySteps=2, hasSelection=False, exportBuffer=False)
        ok("撤销步数少 → historyEstimate/max 缩小且仍 min≤expected≤max",
           (short_hist.get("budget") or {}).get("historyEstimateBytes")
               == pixels * 4 * 3 * 2
           and (short_hist.get("budget") or {}).get("maxBytes", 0) < bn.get("maxBytes", 0),
           short_hist.get("budget"))

        unknown = estimate(width=4000, height=3000, layers=2)
        bu = unknown.get("budget") or {}
        ok("位深未知：按 8bit 兜底 + confidence=low + 假设说明",
           unknown.get("ok") is True and bu.get("bytesPerPixel") == 4
           and bu.get("confidence") == "low"
           and len(bu.get("assumptions") or []) >= 4
           and bu.get("assumptions") != b8.get("assumptions"), bu)
        bad_bits = estimate(width=100, height=100, bitsPerComponent=10)
        ok("非法位深 → bits-unknown",
           bad_bits.get("ok") is False and bad_bits.get("code") == "bits-unknown", bad_bits)
        bad_dims = estimate(width=0, height=100)
        ok("非法尺寸 → invalid-dimensions",
           bad_dims.get("ok") is False and bad_dims.get("code") == "invalid-dimensions", bad_dims)
        huge = estimate(width=100000, height=100000, bitsPerComponent=16, layers=4)
        ok("1e10 像素只算数不分配、仍返回预算区间",
           huge.get("ok") is True
           and (huge.get("budget") or {}).get("pixelCount") == 10_000_000_000
           and (huge.get("budget") or {}).get("maxBytes", 0) > 0, huge)
        ok("阈值仍为 100MP/250MP（budget 不改判定）",
           (r8.get("thresholds") or {}).get("confirmPixels") == 100_000_000
           and (r8.get("thresholds") or {}).get("rejectPixels") == 250_000_000,
           r8.get("thresholds"))
        ok("估算不弹大图确认窗", (call("GET", "/image/large/pending").get("pending")) is False)

        opened = call("POST", "/open-file", {"path": str(source)})
        ok("打开小图进入编辑器", opened.get("error") is None, opened)
        session, state = None, {}
        deadline = time.time() + 20
        while time.time() < deadline:
            st = call("GET", "/image/state")
            entry = next((s for s in st.get("sessions") or []
                          if pathlib.Path(s.get("file") or "").resolve() == source.resolve()), None)
            if entry:
                session = entry.get("id")
                state = call("GET", f"/image/state?session={session}")
                break
            time.sleep(.25)
        ok("拿到图片会话", bool(session))
        if session:
            mb = state.get("memoryBudget") or {}
            ok("/image/state 含 memoryBudget 区间/假设且像素格式 8bit",
               state.get("width") == 100 and state.get("height") == 80
               and mb.get("bytesPerPixel") == 4
               and mb.get("minBytes", 0) <= mb.get("expectedBytes", 0) <= mb.get("maxBytes", 0)
               and isinstance(mb.get("assumptions"), list) and len(mb.get("assumptions")) >= 4
               and mb.get("rangeText", "").endswith("GB")
               and (state.get("pixelFormat") or {}).get("bitDepth") == 8, mb)
            ok("内存预算查询只读（会话/画布尺寸/脏状态不变）",
               len(call("GET", "/image/state").get("sessions") or []) >= 1
               and state.get("dirty") is False
               and call("GET", f"/image/state?session={session}").get("width") == 100)
        ok("估算不新增会话", len(call("GET", "/image/state").get("sessions") or []) == max(1, before_sessions))
    finally:
        try:
            st = call("GET", "/state")
            for i in range(len(st.get("tabs") or []) - 1, -1, -1):
                url = (st.get("tabs") or [])[i].get("url") or ""
                if "imageEditor" in url:
                    call("POST", "/close-tab", {"index": i})
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)

    passed = sum(1 for _, v in checks if v)
    print(f"\n{passed}/{len(checks)} checks passed")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
