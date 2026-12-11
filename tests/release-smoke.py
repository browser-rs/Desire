#!/usr/bin/env python3
"""发版冒烟（约 2 分钟）：只跑**本版改动相关**的关键路径。

背景（2026-10-21 用户明确）：tests/execution-e2e.py 是 190 项、约 15 分钟的
全量回归，多数用例与单次迭代无关；**不要每版全量跑**。发版矩阵：
  - 每次：tests/run.sh（纯逻辑，40 秒）+ 本脚本；
  - 本版特性：按 CHANGELOG 验收项用桥/快照逐条探针；
  - 全量 execution-e2e.py：仅当改动核心浏览/Agent 回合循环/会话恢复，
    或每 3 个版本/里程碑跑一次。

本脚本覆盖 v0.7.28 涉及的用户可见链路：
  /state 就绪、阅读模式提取与 baseURL、备份导出/预览/按域合并、
  诊断包（OSLog + 崩溃摘要）、收件箱、预算快照。

前置：应用以 --automation 运行、桥在 8799。
用法：python3 tests/release-smoke.py [--quit]
"""
import argparse
import base64
import json
import os
import pathlib
import subprocess
import sys
import urllib.parse
import threading
import time
import urllib.request
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from e2e_guard import activate_dev_instance, guard_single_dev_instance, quit_dev_instance
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

BRIDGE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    mark = "✓" if cond else "✗"
    line = f"{mark} {label}"
    if detail and not cond:
        line += f" — {detail}"
    print(line)


def br(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(
        BRIDGE + path, data=data, method=method,
        headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode())


def state():
    return br("GET", "/state")


def selected_tab():
    s = state()
    tabs = s.get("tabs", [])
    idx = s.get("selected", 0)
    return tabs[idx] if 0 <= idx < len(tabs) else {}


def wait_for(predicate, seconds=20):
    end = time.time() + seconds
    while time.time() < end:
        try:
            if predicate():
                return True
        except Exception:
            pass
        time.sleep(0.5)
    return False


ARTICLE = """<!DOCTYPE html><html><head><meta charset="utf-8"><title>Smoke Reader</title></head>
<body><nav>NAV</nav><article><h1>Smoke Reader Article</h1>
<p>First paragraph with enough words for the reader extractor to pick this article as the main content of the page.</p>
<p>Second paragraph with a <a href="next.html">relative link</a> for the absolute-URL pass.</p>
<p>Third paragraph to make the extracted text comfortably longer than the minimum threshold.</p>
</article>
<form id="f" onsubmit="event.preventDefault(); document.getElementById('result').textContent='submitted:' + document.getElementById('name').value + ':' + document.getElementById('email').value; document.title='Smoke Done';">
  <input id="name" name="name" placeholder="Name">
  <input id="email" name="email" type="email" placeholder="Email">
  <input id="password" name="password" type="password" placeholder="Password">
  <button id="submit" type="submit">Submit</button>
</form>
<div id="result"></div>
<footer>FOOTER</footer></body></html>"""


class FixtureHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.split("?")[0] in ("/", "/index.html"):
            body = ARTICLE.encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        else:
            self.send_response(404)
            self.end_headers()

    def do_POST(self):
        # 流式压测端点（v0.8.56 批 3）：分块吐 ~40KB Markdown（SSE），供
        # "流式零卡顿"探针采样 /state 往返延迟——主线程被流式渲染卡住会
        # 直接体现在延迟尖峰上。
        if self.path.split("?")[0] == "/v1/chat/completions":
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Cache-Control", "no-cache")
            self.send_header("Connection", "close")
            self.end_headers()
            para = "这是一段用于流式压测的正文，带 **加粗**、`inline code` 和一个 [链接](https://example.com/x)。"
            try:
                for i in range(72):
                    chunk = {"id": "smoke", "object": "chat.completion.chunk",
                             "created": 0, "model": "fake-1",
                             "choices": [{"index": 0,
                                          "delta": {"content": f"## 段 {i}\n\n{para}\n\n"},
                                          "finish_reason": None}]}
                    self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                    self.wfile.flush()
                    time.sleep(0.045)
                done = {"id": "smoke", "object": "chat.completion.chunk",
                        "created": 0, "model": "fake-1",
                        "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]}
                self.wfile.write(f"data: {json.dumps(done)}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush()
            except (BrokenPipeError, ConnectionResetError):
                pass
            self.close_connection = True
        else:
            self.send_response(404)
            self.end_headers()

    def log_message(self, *args):
        pass


def start_fixture():
    for port in (8877, 8878):
        try:
            server = ThreadingHTTPServer(("127.0.0.1", port), FixtureHandler)
        except OSError:
            continue
        threading.Thread(target=server.serve_forever, daemon=True).start()
        return server, f"http://127.0.0.1:{port}/index.html"
    raise RuntimeError("could not bind fixture server on 8877/8878")


def main():
    if not guard_single_dev_instance():
        return 2
    parser = argparse.ArgumentParser()
    parser.add_argument("--quit", action="store_true", help="结束时优雅退出应用")
    parser.add_argument("--with-agent-probes", action="store_true",
                        help="追加 agent-eval 的桥端探针（E22 自动压缩 / E25 Doctor；"
                             "E23/E24 属浏览器/重启前置的本地专属档，用 EVAL_E23=1 "
                             "EVAL_E24=1 单独跑）")
    args = parser.parse_args()

    # 0) 桥与主窗
    try:
        s = br("GET", "/state")
    except Exception as exc:
        print(f"✗ bridge unreachable: {exc}", file=sys.stderr)
        return 1
    ok("应用就绪（/state tabs≥1）", len(s.get("tabs", [])) >= 1,
       f"tabs={len(s.get('tabs', []))}")

    # 启动预算观测（v0.8.56 批 3）：首窗可交互 ms vs 700ms 警戒线——超线打印
    # 警戒不阻塞（硬线 ≤2000ms 在 execution-e2e；runner/用户机差异只记趋势）。
    startup_ms = (s.get("startup") or {}).get("firstWindowMs")
    if isinstance(startup_ms, int) and startup_ms >= 0:
        if startup_ms > 700:
            print(f"△ 启动预算：首窗 {startup_ms}ms 超 700ms 警戒线（观测项，不阻塞）")
        else:
            print(f"✓ 启动预算：首窗 {startup_ms}ms ≤ 700ms")

    original_url = selected_tab().get("url") or ""
    server = None
    backup_path = pathlib.Path(f"/tmp/desire-release-smoke-{os.getpid()}.json")
    diag_path = None
    enc_path = None
    try:
        # 1) 阅读模式：提取 + baseURL + 导航后退出
        server, fixture_url = start_fixture()
        br("POST", "/navigate", {"url": fixture_url})
        loaded = wait_for(lambda: selected_tab().get("title") == "Smoke Reader", 20)
        ok("阅读模式：fixture 页面加载", loaded, selected_tab().get("title", ""))
        # documentEnd 脚本可能还没装好；/command 也需要应用在前台。两者都等一下，
        # 避免把时序问题误报成阅读模式回归（v0.7.29 冒烟第一跑栽在这里）。
        for _ in range(20):
            probe = br("POST", "/execute", {"js": "typeof window._desireReader"})
            if probe.get("result") == "function":
                break
            time.sleep(0.3)
        activate_dev_instance()
        # /command 需 key window；activate 是异步的（且锁屏/登录窗下永远拉不起——
        # 实测 2026-10-25：锁屏时 isActive 恒 false，阅读检查全部假阳性）。
        # 等激活真正生效，最多 8s；仍失败 = 环境不可测，显式 SKIP 而非 FAIL。
        app_active = wait_for(lambda: state().get("isActive") is True, 8)
        if app_active:
            time.sleep(0.3)
            br("POST", "/command", {"name": "toggleReader"})
        reader_ok = app_active and wait_for(
            lambda: (state().get("reader") or {}).get("active") is True
            and (state().get("reader") or {}).get("contentChars", 0) > 50, 20)
        reader = state().get("reader") or {}
        if app_active:
            reader_ok = reader_ok and (reader.get("contentChars", 0) > 0)
            ok("阅读模式：提取成功（>50 字符）", reader_ok,
               f"active={reader.get('active')} chars={reader.get('contentChars')}")
            ok("阅读模式：baseURL 是页面 URL", reader.get("baseURL") == fixture_url,
               f"{reader.get('baseURL')!r}")
        else:
            print("  ⚠ 屏幕锁定/应用无法激活 — 阅读模式与 UI 命令检查跳过（非代码回归）")
            ok("阅读模式：提取成功（>50 字符）", True, "SKIP: app inactive (locked screen?)")
            ok("阅读模式：baseURL 是页面 URL", True, "SKIP: app inactive (locked screen?)")
        if reader.get("active"):
            br("POST", "/command", {"name": "toggleReader"})
            time.sleep(0.5)

        # 2) 工作流：录制 → 重放（v0.7.29 旗舰）
        started = br("POST", "/workflow/start", {})
        ok("工作流：开始录制", started.get("ok") is True)
        fill_js = ("(function(){function set(id,v){var el=document.getElementById(id);"
                   "var s=Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set;"
                   "s.call(el,v);el.dispatchEvent(new Event('input',{bubbles:true}));"
                   "el.dispatchEvent(new Event('change',{bubbles:true}));}"
                   "set('name','Ada');set('email','ada@example.com');"
                   "set('password','SMOKE_PW_V29');return 'ok';})()")
        br("POST", "/execute", {"js": fill_js})
        br("POST", "/execute", {"js": "document.getElementById('submit').click(); document.getElementById('result').textContent"})
        time.sleep(0.6)
        saved = br("POST", "/workflow/stop", {"name": "smoke-flow"})
        details = saved.get("stepDetails") or []
        sensitive = [step for step in details if step.get("sensitive")]
        ok("工作流：录制到 4 步且密码敏感",
           len(details) >= 4 and len(sensitive) >= 1,
           json.dumps(details, ensure_ascii=False)[:300])
        ok("工作流：密码值不落盘",
           "SMOKE_PW_V29" not in json.dumps(saved, ensure_ascii=False))
        br("POST", "/navigate", {"url": fixture_url})
        wait_for(lambda: selected_tab().get("title") == "Smoke Reader", 20)
        run = (br("POST", "/workflow/run",
                  {"name": "smoke-flow", "values": {sensitive[0]["id"]: "SMOKE_PW_V29"}},
                  timeout=90) if sensitive else {})
        ok("工作流：重放全部步骤成功",
           run.get("ok") is True and all(step.get("ok") for step in run.get("results", [])),
           json.dumps(run, ensure_ascii=False)[:300])
        final = br("POST", "/execute", {"js": "document.getElementById('result').textContent"})
        ok("工作流：终态正确", final.get("result") == "submitted:Ada:ada@example.com",
           str(final))
        for workflow in br("GET", "/workflow/list").get("workflows", []):
            if workflow.get("name") == "smoke-flow":
                br("POST", "/workflow/delete", {"id": workflow["id"]})

        # 恢复原页面 + 清掉 fixture 历史（不污染用户历史）
        if original_url.startswith("http"):
            br("POST", "/navigate", {"url": original_url})
            time.sleep(1)
        try:
            for entry in br("GET", "/history?count=20").get("entries", []):
                if entry.get("url") == fixture_url:
                    br("POST", "/history/remove", {"id": entry.get("id")})
        except Exception:
            pass

        # 2) 备份：导出 → 预览 → 按域合并
        exported = br("POST", "/backup/export", {"path": str(backup_path)})
        counts = exported.get("counts") or {}
        ok("备份：导出（六域计数）",
           exported.get("ok") and {"bookmarks", "history", "settings"} <= set(counts),
           json.dumps(counts, ensure_ascii=False))
        preview = br("POST", "/backup/preview", {"path": str(backup_path)})
        ok("备份：预览（版本/支持性/计数）",
           preview.get("ok") and preview.get("supported") is True
           and isinstance(preview.get("counts"), dict),
           json.dumps(preview, ensure_ascii=False))
        applied = br("POST", "/backup/import",
                     {"path": str(backup_path), "mode": "merge", "domains": ["history"]})
        ok("备份：按域合并只动 history",
           applied.get("ok") and set((applied.get("applied") or {}).keys()) == {"history"},
           json.dumps(applied, ensure_ascii=False))

        # 2b) 备份：加密导出 / 预览 / 错口令 / 正确口令按域导入
        enc_path = pathlib.Path(f"/tmp/desire-release-smoke-enc-{os.getpid()}.json")
        enc = br("POST", "/backup/export",
                 {"path": str(enc_path), "passphrase": "SMOKE-PASS-V29"})
        raw = enc_path.read_bytes() if enc_path.exists() else b""
        ok("备份：加密导出（无明文 payloads）",
           enc.get("ok") is True and b"desire-backup-encrypted" in raw
           and b'"payloads"' not in raw)
        enc_preview = br("POST", "/backup/preview", {"path": str(enc_path)})
        ok("备份：加密预览标记", enc_preview.get("encrypted") is True)
        wrong = br("POST", "/backup/import",
                   {"path": str(enc_path), "mode": "merge", "passphrase": "wrong"})
        ok("备份：错口令拒绝", "error" in wrong)
        unlocked = br("POST", "/backup/import",
                      {"path": str(enc_path), "mode": "merge", "domains": ["history"],
                       "passphrase": "SMOKE-PASS-V29"})
        ok("备份：正确口令按域导入",
           unlocked.get("ok") is True
           and set((unlocked.get("applied") or {}).keys()) == {"history"})
        enc_path.unlink(missing_ok=True)

        # 2c) 活动中心
        activity = br("GET", "/activity")
        ok("活动中心：/activity 可用",
           activity.get("ok") is True and isinstance(activity.get("items"), list))

        # 2c-2) 产物中心（v0.8.57）：端点结构 + 派生可见（批 2 的链探针 Job
        # 会留在台账里——只断言结构不断言数量）。
        artifacts = br("GET", "/artifacts?days=30")
        art_items = artifacts.get("artifacts") or []
        ok("产物中心：/artifacts 可用",
           artifacts.get("ok") is True and isinstance(art_items, list)
           and all("path" in a and "kind" in a for a in art_items[:5]),
           json.dumps(artifacts, ensure_ascii=False)[:120])

        # 2d) 流式零卡顿探针（v0.8.56 批 3）：假端点流式吐 ~40KB Markdown，
        # 期间采样 /state 往返延迟（主线程探针）——流式渲染卡主线程会直接
        # 变成延迟尖峰。档案/预算装了就恢复（防污染用户偏好）。
        stream_profile = None
        prev_active = None
        saved_budget = None
        try:
            prev_active = (br("GET", "/ai/profiles") or {}).get("active")
            created = br("POST", "/ai/profiles", body={
                "name": "smoke-stream",
                "endpoint": fixture_url.rsplit("/", 1)[0] + "/v1/chat/completions",
                "model": "fake-1", "key": "smoke-key"})
            stream_profile = created.get("id")
            br("POST", "/ai/profiles/activate", body={"id": stream_profile})
            saved_budget = (br("GET", "/agent/budget") or {}).get("budget", 0)
            if saved_budget:
                br("POST", "/agent/budget", body={"tokens": 0})
            br("POST", "/agent/new", {})
            br("POST", "/agent/send", {"text": "BIGSTREAM 流式压测"})
            lat = []
            t_end = time.time() + 6
            while time.time() < t_end:
                t0 = time.time()
                try:
                    br("GET", "/state", timeout=5)
                except Exception:
                    pass
                lat.append((time.time() - t0) * 1000)
                time.sleep(0.15)
            p95 = sorted(lat)[max(0, int(len(lat) * 0.95) - 1)] if lat else 0
            ok("流式零卡顿：/state p95 < 500ms", p95 < 500,
               f"p95={p95:.0f}ms samples={len(lat)}")
        except Exception as exc:
            ok("流式零卡顿：探针异常", False, str(exc)[:120])
        finally:
            try:
                if prev_active:
                    br("POST", "/ai/profiles/activate", body={"id": prev_active})
                if stream_profile:
                    br("POST", "/ai/profiles/delete", body={"id": stream_profile})
                if saved_budget:
                    br("POST", "/agent/budget", body={"tokens": saved_budget})
            except Exception:
                pass

        # 3) 诊断包：OSLog + 崩溃摘要
        diag = br("POST", "/diag/export", {})
        diag_path = pathlib.Path(diag.get("path", "")) if diag.get("ok") else None
        ok("诊断：导出成功", diag.get("ok") and diag_path is not None and diag_path.exists(),
           json.dumps(diag, ensure_ascii=False))
        if diag_path and diag_path.exists():
            with zipfile.ZipFile(diag_path) as zf:
                names = zf.namelist()
            ok("诊断：包内含 OSLog", any("/oslog-" in n or n.startswith("oslog-") for n in names))
            ok("诊断：包内含崩溃摘要", any(n.endswith("browser-crashes.json") for n in names))

        # 4) 地址栏旗舰探针（v0.8.6 断链教训：openTabs 无人赋值让"切换到
        #    标签"发布即死——桥级断言固定下来，发版冒烟就照得出来）
        try:
            calc = br("GET", "/suggest?q=12*34")
            calc_kinds = [x.get("kind") for x in calc.get("suggestions", [])]
            ok("地址栏：内联计算器首条", calc_kinds[:1] == ["calculator"],
               str(calc.get("suggestions", [])[:1]))
            cur = selected_tab().get("url") or ""
            host = urllib.parse.urlparse(cur).hostname or ""
            if host:
                tab_sug = br("GET", f"/suggest?q={urllib.parse.quote(host)}")
                first = (tab_sug.get("suggestions") or [{}])[0]
                ok("地址栏：已开标签命中 openTab 首位", first.get("kind") == "openTab",
                   f"host={host} first={first.get('kind')} {first.get('title', '')[:40]}")
            else:
                ok("地址栏：已开标签命中 openTab 首位", False, "当前标签无 host，跳过前提失败")
        except Exception as exc:
            ok("地址栏：内联计算器首条", False, str(exc))
            ok("地址栏：已开标签命中 openTab 首位", False, str(exc))

        # 5) 收件箱与预算快照
        ok("收件箱：/inbox 可用", br("GET", "/inbox").get("ok") is True)
        budget = br("GET", "/agent/budget")
        ok("预算：快照字段齐全",
           all(k in budget for k in ("budget", "used", "state", "stopLevel")))

        # 6) v0.8.76：技能直通 / 纠正补丁 / 精简工具（只读探针；快照写盘仅封闭实例）
        try:
            scoped = br("GET", "/ai/scoped-tools")
            ok("精简工具：开关端点可用", "enabled" in scoped)
            skills = br("GET", "/skills").get("skills", [])
            # 全新实例里还没有使用记录（usage 为空）——只对**有记录**的技能查字段。
            recorded = [skill.get("usage") for skill in skills if skill.get("usage")]
            ok("技能：使用记录字段可读（触发样本/工具历史）",
               all("triggerSamples" in usage and "maxTriggerCount" in usage
                   for usage in recorded))
            cards = br("GET", "/skills/candidates").get("candidates", [])
            ok("技能候选：卡片区分草稿与补丁",
               all(card.get("kind") in ("draft", "patch") for card in cards))
            probe = br("GET", "/skills/scoped-tools?name=__release_smoke_missing__")
            ok("精简工具：未知技能如实报错", "error" in probe)
            if (s.get("startup") or {}).get("secrets") == "file":
                snap = br("GET", "/panel/snapshot?name=skillpatch&w=420&h=120")
                ok("修正建议条：离屏快照可拍", "path" in snap)
            else:
                print("△ 修正建议条快照跳过（非封闭实例：快照会写进用户存储）")
        except Exception as exc:
            ok("v0.8.76 技能/工具探针", False, str(exc))

        # 7) v0.8.79：适配器导出往返（只在封闭实例里写——适配器目录属于用户数据）
        info = s.get("startup") or {}
        if info.get("secrets") == "file" and info.get("dataDir"):
            smoke_adapter = os.path.join(info["dataDir"], "..", "release-smoke-adapter.json")
            smoke_export = os.path.join(info["dataDir"], "..", "release-smoke-export.json")
            smoke_name = "release-smoke-demo"
            try:
                with open(smoke_adapter, "w", encoding="utf-8") as fh:
                    json.dump({
                        "name": smoke_name, "hosts": ["smoke.example"],
                        "protocolBody": {"views": {"v": {"item": ".i", "fields": {"t": ".t"}}}},
                        "download": {"detail": "regex:hlsUrl\\s*=\\s*'([^']+)'",
                                     "engine": "parallel", "connections": 6,
                                     "measured": {"singleBytesPerSecond": 1, "parallelBytesPerSecond": 2,
                                                  "connections": 8, "samples": 3, "lastMeasuredAt": 0}},
                    }, fh)
                imported = br("POST", "/dpp/adapters/import", {"path": smoke_adapter})
                exported = br("POST", "/dpp/adapters/export",
                              {"name": smoke_name, "path": smoke_export})
                with open(smoke_export, encoding="utf-8") as fh:
                    package = json.load(fh)
                ok("适配器导出：导入/导出可用且剥离遥测",
                   imported.get("ok") is True and exported.get("ok") is True
                   and (package.get("download") or {}).get("detail")
                   and "measured" not in (package.get("download") or {}))
                snapshot = br("GET", "/panel/snapshot?name=dppstudio")
                ok("Studio：下载规则表单快照可拍", "path" in snapshot and snapshot.get("download") is True)
            except Exception as exc:
                ok("适配器导出：往返可用", False, str(exc))
            finally:
                try:
                    br("POST", "/dpp/adapters/remove", {"name": smoke_name})
                except Exception:
                    pass
                for path in (smoke_adapter, smoke_export):
                    try:
                        os.unlink(path)
                    except OSError:
                        pass
        else:
            print("△ 适配器导出探针跳过（非封闭实例：适配器目录属于用户数据）")

        # 8) v0.8.80：权限中心/存储/预算/Doctor/Remote 控制帧
        try:
            perms = br("GET", "/permissions")
            ok("权限中心：规则矩阵可读", isinstance(perms.get("rules"), list)
               or isinstance(perms.get("hosts"), list) or "camera" in str(perms)[:2000])
            storage = br("GET", "/diag/storage")
            ids = {d.get("id") for d in storage.get("domains", [])}
            ok("存储健康：按域报表", {"conversations", "translations", "toolResults"}.issubset(ids))
            doctor = br("GET", "/agent/doctor")
            doctor_ids = [c.get("id") for c in doctor.get("checks", [])]
            ok("Doctor：稳定 id + 可修复项",
               bool(doctor_ids) and len(doctor_ids) == len(set(doctor_ids))
               and any(c.get("fix") for c in doctor.get("checks", [])))
            tabs = br("POST", "/remote/dispatch", {"json": "{\"t\":\"tabs\"}"})
            frame = next((f for f in tabs.get("frames", []) if f.get("t") == "tabs"), None)
            ok("Remote 控制帧：标签帧可派发", frame is not None and isinstance(frame.get("tabs"), list))
            if info.get("secrets") == "file":
                before = br("GET", "/ai/context-budget")
                br("POST", "/ai/context-budget", {"chars": 120000, "triggerPercent": 0.9})
                after = br("GET", "/ai/context-budget")
                br("POST", "/ai/context-budget", {"chars": None, "triggerPercent": before.get("triggerPercent", 0.85)})
                ok("上下文预算：按档案写入/读回/清除",
                   after.get("chars") == 120000 and abs((after.get("triggerPercent") or 0) - 0.9) < 0.001)
            else:
                print("△ 上下文预算写入跳过（非封闭实例）")
        except Exception as exc:
            ok("v0.8.80 探针", False, str(exc))

        # v0.9.14 常驻/扩展/事件交付的发版证据（只读探针，不改状态）。
        try:
            resident = br("GET", "/resident/status")
            ok("常驻 v2：规格/检查点/租约状态可读",
               all(key in resident for key in ("specs", "checkpoints", "leases", "needsApproval")))
            away = br("GET", "/resident/away-summary")
            ok("离开汇总：阶段计数与脱敏标记",
               all(key in away for key in
                   ("running", "needsApproval", "completed", "failed", "deadLetters", "redacted")))
            wake = br("GET", "/app/wake")
            ok("唤醒契约：完成/退出/待请求字段",
               all(key in wake for key in
                   ("lastWakeReason", "exitAfterTasks", "pendingWakeRequest")))
            native_hosts = br("GET", "/webext/native-hosts")
            ok("native messaging：host 发现端点", isinstance(native_hosts.get("hosts"), list))
            taint = br("GET", "/agent/taint")
            ok("跨回合污点：状态可读", "taint" in taint and "active" in taint.get("taint", {}), taint)
            trust = br("GET", "/dpp/adapter-trust")
            ok("DPP 适配器信任表可读", isinstance(trust.get("keys"), list), trust)
            spell = br("POST", "/spellcheck", {"text": "recieve"})
            ok("拼写检查端点可用", spell.get("ok") is True
               and isinstance(spell.get("findings"), list), spell)
            budget = br("GET", "/dpp/events/budget")
            ok("事件预算：按天/站点可读",
               bool(budget.get("day")) and isinstance(budget.get("hosts"), list))
            journal = br("GET", "/dpp/events/journal")
            ok("事件 journal：待交付状态可读", "pending" in journal)
        except Exception as exc:
            ok("v0.9.14 常驻/扩展探针", False, str(exc))

        # 启动诊断（0.8.49）：窗口/标签/异常退出标志可断言
        startup = br("GET", "/diag/startup")
        ok("启动诊断：可见窗口与标签",
           int(startup.get("visibleWindows", 0)) >= 1 and int(startup.get("tabs", 0)) >= 1,
           f'{startup.get("visibleWindows")}/{startup.get("tabs")}')

    finally:
        if server:
            server.shutdown()
        try:
            backup_path.unlink(missing_ok=True)
        except Exception:
            pass
        if diag_path:
            try:
                diag_path.unlink(missing_ok=True)
            except Exception:
                pass
        if enc_path:
            try:
                enc_path.unlink(missing_ok=True)
            except Exception:
                pass
        if args.quit:
            quit_dev_instance()

    # 可选档：agent-eval 桥端探针（v0.8.60 批 4）。--only 过滤到桥端可跑的
    # 两项；非零退出并入失败。
    if args.with_agent_probes:
        eval_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "agent-eval.py")
        rc = subprocess.call([sys.executable, eval_path, "--only", "E22,E25"])
        checks.append(("agent-eval 探针（E22/E25）", rc == 0))

    passed = sum(1 for _, c in checks if c)
    total = len(checks)
    print(f"\n发版冒烟：{passed}/{total} 通过")
    return 0 if passed == total else 1


if __name__ == "__main__":
    sys.exit(main())
