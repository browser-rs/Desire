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

        # 双语轨与字幕列表（v0.8.96 件 3）：新工程 → 两条文字轨 → 按轨导出 / 双语合并 /
        # 列表的合并、拆分、改时间、删除、改名。
        bridge("POST", "/video/edit", {"action": "new"})
        zh = work / "zh.srt"
        zh.write_text("1\n00:00:00,000 --> 00:00:02,000\n你好，世界。\n\n"
                      "2\n00:00:03,000 --> 00:00:05,500\n第二段。\n", encoding="utf-8")
        en = work / "en.srt"
        en.write_text("1\n00:00:00,000 --> 00:00:02,000\nHello, world.\n\n"
                      "2\n00:00:03,000 --> 00:00:05,500\nSecond part.\n", encoding="utf-8")
        first = bridge("POST", "/video/edit", {"action": "subtitles", "op": "list"})
        track1 = (first.get("tracks") or [{}])[0].get("id")
        ok("新工程有默认文字轨", bool(track1), str(first)[:200])
        added_zh = bridge("POST", "/video/edit",
                          {"action": "addsubtitles", "path": str(zh), "track": track1})
        ok("中文字幕进第一条轨", added_zh.get("added") == 2, str(added_zh))
        track2 = bridge("POST", "/video/edit",
                        {"action": "track", "op": "add", "kind": "text", "name": "en"}).get("id")
        ok("新建第二条文字轨", bool(track2), str(track2))
        added_en = bridge("POST", "/video/edit",
                          {"action": "addsubtitles", "path": str(en), "track": track2})
        ok("英文字幕进第二条轨", added_en.get("added") == 2, str(added_en))

        zh_out = work / "zh-out.srt"
        en_out = work / "en-out.srt"
        bi_out = work / "bi-out.srt"
        bridge("POST", "/video/edit",
               {"action": "exportsubtitles", "path": str(zh_out), "track": track1})
        bridge("POST", "/video/edit",
               {"action": "exportsubtitles", "path": str(en_out), "track": track2})
        bi = bridge("POST", "/video/edit",
                    {"action": "exportsubtitles", "path": str(bi_out), "bilingual": True})
        zh_text = zh_out.read_text(encoding="utf-8") if zh_out.is_file() else ""
        en_text = en_out.read_text(encoding="utf-8") if en_out.is_file() else ""
        bi_text = bi_out.read_text(encoding="utf-8") if bi_out.is_file() else ""
        ok("按轨导出中文", "你好，世界。" in zh_text and "Hello" not in zh_text, zh_text[:120])
        ok("按轨导出英文", "Hello, world." in en_text and "你好" not in en_text, en_text[:120])
        ok("双语导出两条", bi.get("count") == 2 and "你好，世界。" in bi_text
           and "Hello, world." in bi_text, str(bi) + bi_text[:160])
        ok("双语每条两行",
           all(len(block.splitlines()) >= 2 for block in bi_text.strip().split("\n\n")),
           bi_text[:200])

        rows = bridge("POST", "/video/edit",
                      {"action": "subtitles", "op": "list", "track": track1}).get("rows") or []
        ok("字幕列表两行", len(rows) == 2, str(rows)[:200])
        merged = bridge("POST", "/video/edit",
                        {"action": "subtitles", "op": "merge", "track": track1, "index": 0})
        rows2 = bridge("POST", "/video/edit",
                       {"action": "subtitles", "op": "list", "track": track1}).get("rows") or []
        ok("合并相邻两条", merged.get("ok") is True and len(rows2) == 1
           and "你好，世界。第二段。" in rows2[0]["text"], str(rows2))
        split = bridge("POST", "/video/edit",
                       {"action": "subtitles", "op": "split", "track": track1, "index": 0})
        rows3 = bridge("POST", "/video/edit",
                       {"action": "subtitles", "op": "list", "track": track1}).get("rows") or []
        ok("拆分一条 → 两条", split.get("ok") is True and len(rows3) == 2, str(rows3))
        retime = bridge("POST", "/video/edit",
                        {"action": "subtitles", "op": "retime", "track": track1,
                         "index": 0, "start": 0.5, "end": 1.5})
        rows4 = bridge("POST", "/video/edit",
                       {"action": "subtitles", "op": "list", "track": track1}).get("rows") or []
        ok("改入出点", retime.get("ok") is True and abs(rows4[0]["start"] - 0.5) < 0.001,
           str(rows4)[:200])
        deleted = bridge("POST", "/video/edit",
                         {"action": "subtitles", "op": "delete", "track": track1,
                          "id": rows4[0]["id"]})
        rows5 = bridge("POST", "/video/edit",
                       {"action": "subtitles", "op": "list", "track": track1}).get("rows") or []
        ok("删除一条", deleted.get("ok") is True and len(rows5) == 1, str(rows5))
        renamed = bridge("POST", "/video/edit",
                         {"action": "subtitles", "op": "rename", "track": track1, "name": "中文"})
        tracks_now = bridge("POST", "/video/edit",
                            {"action": "subtitles", "op": "list"}).get("tracks") or []
        ok("文字轨改名", renamed.get("ok") is True
           and any(t.get("name") == "中文" for t in tracks_now), str(tracks_now))

        # 字幕端上翻译（v0.8.96 件 4）：假引擎（不碰语言包）→ 新译轨，时间与源轨一致。
        bridge("POST", "/translate/mock", {"enabled": True})
        started_tr = bridge("POST", "/videopro/subtitles/translate",
                            {"track": track2, "target": "zh-Hans"})
        job = started_tr.get("id")
        ok("字幕翻译任务已受理", bool(job), str(started_tr))
        if job:
            final = wait_condition(
                "字幕翻译结束",
                lambda: (lambda s: s if s.get("state") in ("done", "failed", "cancelled")
                         else None)(
                    bridge("GET", f"/videopro/subtitles/translate/status?id={job}")), timeout=30)
            ok("字幕翻译完成", final.get("state") == "done", str(final))
            new_track = final.get("track")
            rows_tr = bridge("POST", "/video/edit",
                             {"action": "subtitles", "op": "list",
                              "track": new_track}).get("rows") or []
            src_rows = bridge("POST", "/video/edit",
                              {"action": "subtitles", "op": "list",
                               "track": track2}).get("rows") or []
            ok("译轨两条", len(rows_tr) == 2, str(rows_tr))
            ok("译文带假引擎标记", all(r["text"].startswith("【译】") for r in rows_tr),
               str(rows_tr))
            ok("译轨与源轨时间一致",
               [round(r["start"], 3) for r in rows_tr]
               == [round(r["start"], 3) for r in src_rows], str(rows_tr))
        bridge("POST", "/translate/mock", {"enabled": False})

        # 转写进度 / 取消（v0.8.96 件 5）：假任务走同一套状态机（不起 Speech）。
        mock_job = bridge("POST", "/videopro/transcribe/mock-job",
                          {"steps": 20, "delayMs": 100}).get("id")
        ok("假转写任务已受理", bool(mock_job), str(mock_job))
        if mock_job:
            progressed = wait_condition(
                "进度增长",
                lambda: (lambda s: s if (s.get("progress") or 0) > 0 else None)(
                    bridge("GET", f"/videopro/transcribe/status?id={mock_job}")), timeout=10)
            ok("转写有进度", (progressed.get("progress") or 0) > 0, str(progressed))
            bridge("POST", "/videopro/transcribe/cancel", {"id": mock_job})
            final_mock = wait_condition(
                "取消终态",
                lambda: (lambda s: s if s.get("state") in ("cancelled", "done", "failed")
                         else None)(
                    bridge("GET", f"/videopro/transcribe/status?id={mock_job}")), timeout=10)
            ok("取消后终态 cancelled", final_mock.get("state") == "cancelled", str(final_mock))

        # 讲解视频字幕进工程（v0.8.96 件 5）：短分镜（1 段、文字卡片）→ 工程文字轨有
        # 字幕；captions=false 时工程里没有字幕片段（.srt 仍另存）。
        def explainer_project(captions):
            resp = bridge("POST", "/explainer/start", {
                "storyboard": {"segments": [
                    {"title": "One", "narration": "Hello there. This is a caption test.",
                     "visual": "card"},
                ], "length": 30},
                "title": f"Caption E2E {'on' if captions else 'off'}",
                "captions": captions,
                "wait": True,
            }, timeout=300)
            return resp, resp.get("project") or ""

        def text_clips(path):
            if not path or not pathlib.Path(path).is_file():
                return []
            data = json.loads(pathlib.Path(path).read_text(encoding="utf-8"))
            out = []
            for track in data.get("tracks", []):
                if track.get("kind") == "text":
                    out.extend(track.get("clips", []))
            return out

        resp_on, project_on = explainer_project(True)
        ok("讲解视频出片（captions 开）", resp_on.get("state") == "done" and bool(project_on),
           str(resp_on)[:300])
        clips_on = text_clips(project_on)
        ok("讲解视频工程含字幕", len(clips_on) >= 2, str(len(clips_on)))
        ok("字幕文字来自旁白",
           any("Hello" in (c.get("text") or "") for c in clips_on), str(clips_on[:2]))
        resp_off, project_off = explainer_project(False)
        clips_off = text_clips(project_off)
        ok("captions=false 不进工程", resp_off.get("state") == "done" and not clips_off,
           str(len(clips_off)))

        # 真转写：用一个**未装语言包**的语言 → 明确失败（不弹 TCC、不自动下载）。
        # 系统语言（zh-CN）的包可能已被用户装上（真转写验证），不能假设它没装。
        probe_lang = "ja-JP"
        pack = bridge("GET", f"/videopro/transcribe/pack?language={probe_lang}")
        if pack.get("status") == "installed":
            ok("语言包检查（跳过：ja-JP 语言包已安装）", True)
        else:
            dummy = work / "dummy.mp4"
            dummy.write_bytes(b"\x00" * 16)
            started = bridge("POST", "/videopro/transcribe",
                             {"path": str(dummy), "language": probe_lang})
            job_id = started.get("id")
            ok("真转写任务已受理", bool(job_id), str(started))
            if job_id:
                final = wait_condition(
                    "转写任务结束",
                    lambda: (lambda s: s if s.get("state") in ("done", "failed") else None)(
                        bridge("GET", f"/videopro/transcribe/status?id={job_id}")), timeout=30)
                ok("语言包未安装时明确失败并说明原因",
                   final.get("state") == "failed"
                   and "language pack" in (final.get("error") or "").lower(),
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
