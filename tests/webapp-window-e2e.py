#!/usr/bin/env python3
"""网页应用窗口 E2E（v0.8.96 件 1）。

封闭实例（后台）上装一个指向本地 fixture 的网页应用 → 打开应用窗 →
① 下载（附件头 / <a download>）进同一个 DownloadStore、文件落 <dataDir>/downloads；
② 摄像头/麦克风的站点拒绝规则在应用窗里生效（getUserMedia 立刻 NotAllowedError，
   不弹系统提示——拒绝路径不碰 TCC）；
③ 选文件走 UploadIntent（桥预置文件 → 点 input[type=file] → onchange 拿到文件名）。

绝不动 /Applications；fixture 服务只在 127.0.0.1 的随机端口上跑。

用法：python3 tests/webapp-window-e2e.py [--keep]
"""

import http.server
import json
import os
import pathlib
import shutil
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[1]
BRIDGE = "http://127.0.0.1:8799"
ISOLATED_PREFS = "me.siwi.Desire.automation"

PAGE = """<!doctype html>
<html><head><meta charset="utf-8"><title>Window E2E</title></head>
<body>
<h1 id="h">Window E2E</h1>
<a id="dl" href="/probe.bin" download="probe.bin">download</a>
<input id="f" type="file" onchange="window.__log.push('file:'+this.files[0].name)">
<script>
window.__log = [];
window.__popupLog = [];
window.addEventListener('message', e => window.__popupLog.push('msg:' + e.data));
function openPopup() { window.open('/popup', 'auth', 'width=420,height=320'); return 'opened'; }
function tryDialogs() {
  alert('probe');
  const c = confirm('probe');
  const p = prompt('probe', 'x');
  window.__log.push('dialog:' + c + ':' + p);
  return JSON.stringify(window.__log);
}
function tryGeo() {
  return new Promise(resolve => {
    navigator.geolocation.getCurrentPosition(
      () => { window.__log.push('geo:granted'); resolve('granted'); },
      (e) => { window.__log.push('geo:denied:' + e.code); resolve('denied'); },
      { timeout: 4000 });
  });
}
</script>
</body></html>
"""

PROBE_BYTES = b"desire-webapp-window-probe\n" * 64

POPUP_PAGE = """<!doctype html>
<html><head><meta charset="utf-8"><title>Popup</title></head>
<body><script>
try { window.opener && window.opener.postMessage('code=abc', '*'); } catch (e) {}
setTimeout(() => window.close(), 300);
</script></body></html>
"""


class FixtureHandler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):  # noqa: N802
        if self.path == "/":
            body = PAGE.encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        elif self.path == "/probe.bin":
            self.send_response(200)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Content-Disposition", 'attachment; filename="probe.bin"')
            self.send_header("Content-Length", str(len(PROBE_BYTES)))
            self.end_headers()
            self.wfile.write(PROBE_BYTES)
        elif self.path == "/popup":
            body = POPUP_PAGE.encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        else:
            self.send_response(404)
            self.send_header("Content-Length", "0")
            self.end_headers()

    def log_message(self, *args):  # noqa: D401
        pass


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


def bridge(method, path, body=None, timeout=60):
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
    raise RuntimeError("app did not quit")


def launch_fresh():
    out = subprocess.run([str(ROOT / "tools/launch-hermetic.sh"), "--fresh"],
                         capture_output=True, text=True, check=True).stdout
    data_dir = None
    for line in out.splitlines():
        if line.startswith("dataDir:"):
            data_dir = line.split(":", 1)[1].strip()
    if not data_dir:
        raise RuntimeError(f"cannot parse dataDir from launcher output: {out}")
    wait_bridge(data_dir)
    return data_dir


def eval_js(app_id, code, timeout=30):
    return bridge("POST", "/webapps/eval", {"id": app_id, "code": code}, timeout=timeout)


def download_rows():
    return bridge("GET", "/downloads").get("downloads") or []


def web_app_row(app_id):
    apps = bridge("GET", "/webapps").get("apps") or []
    return next((a for a in apps if a.get("id") == app_id), {})


def main():
    keep = "--keep" in sys.argv
    checks = []

    def check(name, condition, detail=""):
        checks.append((name, bool(condition)))
        print(("✓ " if condition else "✗ ") + name + (f"  {detail}" if detail and not condition else ""))

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), FixtureHandler)
    port = server.server_address[1]
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()

    data_dir = launch_fresh()
    try:
        state = bridge("GET", "/state")
        startup = state.get("startup") or {}
        check("封闭实例四项齐全",
              startup.get("dataDir") == data_dir and startup.get("prefs") == "isolated"
              and startup.get("secrets") == "file" and startup.get("windowFrames") == "blocked",
              str(startup))

        created = bridge("POST", "/webapps/add",
                         {"url": f"http://127.0.0.1:{port}/", "name": "Window E2E"})
        app_id = (created.get("app") or {}).get("id")
        check("建网页应用", bool(app_id), str(created))
        if not app_id:
            return 1

        opened = bridge("POST", "/webapps/open", {"id": app_id})
        check("打开应用窗", opened.get("ok") is True, str(opened))

        def window_ready():
            info = bridge("GET", f"/webapps/window?id={app_id}")
            return info if info.get("title") == "Window E2E" else None

        info = wait_condition("应用窗就绪", window_ready, timeout=30)
        check("应用窗状态可查", info.get("open") is True and info.get("url", "").startswith(
            f"http://127.0.0.1:{port}/"), str(info))
        check("窗口 frame 可查", isinstance(info.get("frame"), dict), str(info))
        check("委托在线（弱引用未丢）", info.get("hasUIDelegate") is True
              and info.get("hasNavigationDelegate") is True, str(info))

        # ① 下载：先试 <a download> 的合成点击；没触发就退回主框架导航到附件。
        clicked = eval_js(app_id, "document.getElementById('dl').click(); return 'clicked'")
        check("下载触发脚本执行", clicked.get("ok") is True, str(clicked))

        def finished_probe():
            for row in download_rows():
                if row.get("file") == "probe.bin" and row.get("state") == "completed":
                    return row
            return None

        row = None
        try:
            row = wait_condition("下载完成", finished_probe, timeout=8)
        except AssertionError:
            nav = eval_js(app_id, "location.href = '/probe.bin'; return 'nav'")
            check("导航式下载触发", nav.get("ok") is True, str(nav))
            row = wait_condition("下载完成", finished_probe, timeout=20)
        check("下载进同一个台账", bool(row), str(download_rows())[:400])
        if row:
            path = pathlib.Path(row.get("path") or "")
            check("文件落 dataDir 下载目录", str(path).startswith(data_dir + "/"), row.get("path"))
            check("文件内容完整", path.is_file() and path.read_bytes() == PROBE_BYTES,
                  f"{path} exists={path.is_file()}")
            check("不是无痕下载", row.get("private") is False, str(row))

        # ② 权限：站点拒绝规则在应用窗里生效，且能证明权限委托真的收到了请求。
        # 用定位验证——站点决定在 CoreLocation 之前，拒绝路径不碰 TCC。摄像头 /
        # 麦克风会先碰系统 TCC（弹窗要人点，无人值守会挂），留给用户在场时目测。
        host = "127.0.0.1"
        bridge("POST", "/permissions", {"host": host, "type": "geolocation", "decision": "deny"})
        geo = eval_js(app_id, "await tryGeo(); return JSON.stringify(window.__log)")
        check("权限脚本执行", geo.get("ok") is True, str(geo))
        glog = geo.get("result") or ""
        check("定位被站点规则拒绝", "geo:denied:1" in glog, glog)
        win = bridge("GET", f"/webapps/window?id={app_id}")
        perm = win.get("lastPermission") or {}
        check("应用窗权限委托收到请求", perm.get("type") == "geolocation"
              and perm.get("host") == host, str(win))
        check("应用窗按站点规则拒绝", perm.get("decision") == "deny", str(perm))

        # ③ 选文件：桥预置文件 → 点 file input → onchange 拿到文件名。
        payload = pathlib.Path(data_dir) / "upload-payload.txt"
        payload.write_text("desire upload probe\n")
        armed = bridge("POST", "/upload-intent", {"path": str(payload)})
        check("预置上传文件", armed.get("ok") is True and armed.get("armed") is True, str(armed))
        pick = eval_js(app_id, "document.getElementById('f').click(); return 'clicked'")
        check("文件选择器触发", pick.get("ok") is True, str(pick))

        def file_logged():
            res = eval_js(app_id, "return JSON.stringify(window.__log)")
            text = res.get("result") or ""
            return text if "file:upload-payload.txt" in text else None

        logged = wait_condition("文件交给页面", file_logged, timeout=10)
        check("选文件走上传意图（面板未出现）", "file:upload-payload.txt" in logged, logged)

        # ④ JS 对话框：自动化策略替用户回答（不弹 sheet，页面脚本不卡住）。
        bridge("POST", "/webapps/dialog", {"id": app_id, "policy": "ok"})
        dlg = eval_js(app_id, "return tryDialogs()")
        check("alert/confirm/prompt 可答（ok）", "dialog:true:x" in (dlg.get("result") or ""), str(dlg))
        bridge("POST", "/webapps/dialog", {"id": app_id, "policy": "cancel"})
        dlg = eval_js(app_id, "return tryDialogs()")
        check("confirm/prompt 可答（cancel）", "dialog:false:null" in (dlg.get("result") or ""), str(dlg))
        bridge("POST", "/webapps/dialog", {"id": app_id, "policy": "text", "text": "typed"})
        dlg = eval_js(app_id, "return tryDialogs()")
        check("prompt 可答（text）", "dialog:true:typed" in (dlg.get("result") or ""), str(dlg))
        bridge("POST", "/webapps/dialog", {"id": app_id, "policy": "clear"})

        # ⑤ 弹窗（OAuth）：脚本开的窗口是真弹窗，opener 回跳能到；站点拒绝规则生效。
        opened_popup = eval_js(app_id, "return openPopup()")
        check("弹窗触发脚本执行", opened_popup.get("ok") is True, str(opened_popup))

        def popup_message():
            res = eval_js(app_id, "return JSON.stringify(window.__popupLog)")
            text = res.get("result") or ""
            return text if "msg:code=abc" in text else None

        popup_log = wait_condition("opener 收到回跳消息", popup_message, timeout=10)
        check("OAuth 弹窗保留 opener（postMessage 到达）", "msg:code=abc" in popup_log, popup_log)
        bridge("POST", "/permissions", {"host": host, "type": "popups", "decision": "deny"})
        eval_js(app_id, "return openPopup()")
        time.sleep(1.5)
        res = eval_js(app_id, "return JSON.stringify(window.__popupLog)")
        check("站点拒绝规则拦下弹窗",
              (res.get("result") or "").count("msg:code=abc") == 1, res.get("result"))
        bridge("POST", "/permissions", {"host": host, "type": "popups", "decision": "ask"})

        # ⑥ 钓鱼防护：命中名单 → 取消导航并显示警告；离开后恢复。
        # PSL 在后台解析（resolverReady）；没就绪时判定一律放行——等它就绪再导航。
        bridge("POST", "/safebrowsing", {"action": "enable"})
        bridge("POST", "/safebrowsing", {"action": "fixture", "domains": ["desire-sb-fixture.co.uk"]})
        wait_condition("名单解析器就绪",
                       lambda: bridge("GET", "/safebrowsing").get("resolverReady") is True,
                       timeout=20)
        eval_js(app_id, "location.href = 'http://desire-sb-fixture.co.uk/'; return 'nav'")

        def warning_shown():
            info = bridge("GET", f"/webapps/window?id={app_id}")
            return info if info.get("warningURL") else None

        warn = wait_condition("钓鱼警告出现", warning_shown, timeout=10)
        check("应用窗显示钓鱼警告", warn.get("warningURL") == "http://desire-sb-fixture.co.uk/", str(warn))
        bridge("POST", "/webapps/warning", {"id": app_id, "action": "leave"})
        wait_condition("警告关闭", lambda: not bridge(
            "GET", f"/webapps/window?id={app_id}").get("warningURL"), timeout=5)
        check("离开警告后恢复", not bridge(
            "GET", f"/webapps/window?id={app_id}").get("warningURL"))
        bridge("POST", "/safebrowsing", {"action": "clearFixture"})
        bridge("POST", "/safebrowsing", {"action": "disable"})

        # ⑦ 窗口位置：按应用记，关掉重开恢复。
        target = {"x": 120.0, "y": 140.0, "w": 880.0, "h": 620.0}
        moved = bridge("POST", "/webapps/window/frame", {"id": app_id, **target})
        check("设置窗口 frame", moved.get("ok") is True, str(moved))
        time.sleep(0.8)  # 观察者 0.4s 防抖 + 落盘
        saved = web_app_row(app_id).get("windowFrame") or {}
        check("窗口位置已落盘", abs((saved.get("w") or 0) - 880) < 2
              and abs((saved.get("h") or 0) - 620) < 2, str(saved))
        bridge("POST", "/webapps/close", {"id": app_id})
        wait_condition("窗口关闭", lambda: web_app_row(app_id).get("open") is False, timeout=10)
        bridge("POST", "/webapps/open", {"id": app_id})
        wait_condition("窗口重开", lambda: web_app_row(app_id).get("open") is True, timeout=15)

        def frame_restored():
            info = bridge("GET", f"/webapps/window?id={app_id}")
            frame = info.get("frame") or {}
            if (abs((frame.get("w") or 0) - 880) < 2 and abs((frame.get("h") or 0) - 620) < 2
                    and abs((frame.get("x") or 0) - 120) < 2):
                return info
            return None

        restored = wait_condition("窗口位置恢复", frame_restored, timeout=15)
        check("重开恢复窗口位置", bool(restored), str(restored))

        return 0
    finally:
        try:
            quit_app()
        except Exception:  # noqa: BLE001
            pass
        server.shutdown()
        for _ in range(2):
            subprocess.run(["defaults", "delete", ISOLATED_PREFS],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if keep:
            print(f"kept data dir: {data_dir}")
        else:
            shutil.rmtree(data_dir, ignore_errors=True)
        failed = [name for name, ok in checks if not ok]
        print(f"\n网页应用窗口 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
        for name in failed:
            print(f"  ✗ {name}")
        if failed:
            sys.exit(1)


if __name__ == "__main__":
    sys.exit(main())
