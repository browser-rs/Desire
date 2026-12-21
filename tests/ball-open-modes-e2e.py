#!/usr/bin/env python3
"""悬浮球打开形式 E2E：经典触盘为默认 + Web Apps / 内置页面 / 快捷标签页 / 快捷搜索 / 快捷命令。

覆盖：/agentball 的 mode/expanded 切换与状态回读、内置页面打开 desire:// 页、未知模式/
未知页面忽略、长按兜底全能力盘（showsAll 临时覆盖，收起后回所选模式）、快捷搜索当前
标签导航、新标签搜索、问智能体投递、非法输入守卫、隔离偏好持久化。封闭实例，本地
fixture，不联网、不占前台。
"""
import http.server
import pathlib
import subprocess
import sys
import threading
import time
import urllib.parse

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, ok, require_hermetic, finish

ORIGIN = {"base": ""}
MARKERS = {"created": []}


class Fixture(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        query = urllib.parse.parse_qs(parsed.query)
        name = (query.get("name") or [parsed.path.strip("/") or "index"])[0]
        body = (f"<!doctype html><html><head><meta charset='utf-8'>"
                f"<title>ball-mode-{name}</title></head><body><h1>{name}</h1></body></html>").encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def wait_for(predicate, timeout=12.0, step=0.2):
    deadline = time.time() + timeout
    while True:
        value = predicate()
        if value:
            return value
        if time.time() >= deadline:
            return None
        time.sleep(step)


def state():
    return call("GET", "/state")


def tab_by_index(index):
    for tab in state().get("tabs") or []:
        if tab.get("index") == index:
            return tab
    return None


def close_fixture_tabs():
    """按当前 /state 找 fixture 标签，从右往左关闭（run-targeted 默认 fresh 实例，
    --reuse 时也不留脏标签）。"""
    for _ in range(12):
        tabs = state().get("tabs") or []
        target = None
        for tab in sorted(tabs, key=lambda t: int(t.get("index", -1)), reverse=True):
            url = str(tab.get("url") or "")
            if ORIGIN["base"] and url.startswith(ORIGIN["base"]):
                target = tab.get("index")
                break
        if target is None:
            return
        call("POST", "/close-tab", {"index": target})


def read_isolated_pref(key):
    out = subprocess.run(
        ["defaults", "read", "me.siwi.Desire.automation", key],
        capture_output=True, text=True)
    return out.stdout.strip() if out.returncode == 0 else ""


def main():
    if not require_hermetic():
        return 3
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{server.server_port}"
    ORIGIN["base"] = base
    initial = call("GET", "/agentball")
    was_enabled = bool(initial.get("enabled"))
    was_mode = str(initial.get("openMode") or "hub")
    was_expanded = bool(initial.get("expanded"))
    try:
        call("POST", "/agentball", {"enabled": True, "expanded": False, "showsAll": False})
        modes = ["webApps", "internalPages", "tabs", "quickSearch", "commands", "hub"]
        for mode in modes:
            out = call("POST", "/agentball", {"mode": mode, "expanded": True})
            got = call("GET", "/agentball")
            ok(f"球打开形式：切到 {mode} 并展开回读一致",
               out.get("ok") is True and out.get("openMode") == mode
               and got.get("openMode") == mode and got.get("effectiveMode") == mode
               and got.get("expanded") is True, (out, got))
        # 内置页面：从悬浮球打开 desire:// 页面（标签内页），面板收起。
        call("POST", "/agentball", {"mode": "internalPages", "expanded": True})
        before_internal_tabs = {int(t.get("index")) for t in state().get("tabs") or []}
        opened_internal = call("POST", "/agentball", {"internalPage": "apidebug"})
        internal_tab = wait_for(lambda: next(
            (t for t in state().get("tabs") or []
             if t.get("url") == "desire://apidebug"), None), timeout=15)
        MARKERS["internal"] = {
            "reused": bool(internal_tab and int(internal_tab.get("index")) in before_internal_tabs),
        }
        ok("球内置页面：internalPage 打开 desire:// 页面并收起面板",
           opened_internal.get("ok") is True
           and internal_tab is not None
           and call("GET", "/agentball").get("expanded") is False,
           (opened_internal, internal_tab, state().get("tabs")))
        call("POST", "/agentball", {"mode": "internalPages", "expanded": True})
        before_bad = [t.get("url") for t in state().get("tabs") or []]
        bad_page = call("POST", "/agentball", {"internalPage": "definitely-not-a-page"})
        ok("球内置页面：未知 internalPage 被忽略",
           bad_page.get("ok") is True
           and [t.get("url") for t in state().get("tabs") or []] == before_bad
           and call("GET", "/agentball").get("expanded") is True,
           (bad_page, state().get("tabs")))
        call("POST", "/agentball", {"expanded": False})

        # 未知模式不改变当前选择。
        call("POST", "/agentball", {"mode": "tabs", "expanded": True})
        ignored = call("POST", "/agentball", {"mode": "definitely-not-a-mode"})
        ok("球打开形式：未知模式被忽略",
           ignored.get("openMode") == "tabs"
           and call("GET", "/agentball").get("openMode") == "tabs", ignored)

        # 长按兜底：非经典模式下 showsAll 临时走经典全能力盘；收起后回到所选模式。
        fallback = call("POST", "/agentball", {"mode": "tabs", "showsAll": True, "expanded": True})
        fallback_state = call("GET", "/agentball")
        ok("球打开形式：非经典模式可临时展开经典全能力盘（长按兜底语义）",
           fallback.get("openMode") == "tabs" and fallback_state.get("showsAll") is True
           and fallback_state.get("effectiveMode") == "hub"
           and fallback_state.get("isHubFallback") is True
           and fallback_state.get("expanded") is True, (fallback, fallback_state))
        call("POST", "/agentball", {"expanded": False})
        after_fallback = call("GET", "/agentball")
        ok("球打开形式：兜底收起后 showsAll 复位、仍保留所选模式",
           after_fallback.get("expanded") is False
           and after_fallback.get("showsAll") is False
           and after_fallback.get("openMode") == "tabs"
           and after_fallback.get("effectiveMode") == "tabs", after_fallback)

        # 快捷搜索：当前标签导航（URLResolution 直通 URL）。
        started = call("POST", "/new-tab", {"url": f"{base}/start?name=start"})
        start_index = started.get("index")
        if start_index is not None:
            MARKERS["created"].append(start_index)
        ok("球快捷搜索：准备封闭 fixture 标签",
           start_index is not None and wait_for(
               lambda: (tab_by_index(start_index) or {}).get("url", "").startswith(base)),
           started)
        target = f"{base}/target?name=search"
        call("POST", "/agentball", {
            "mode": "quickSearch", "expanded": True,
            "quickSearch": target, "quickSearchAction": "search"})
        navigated = wait_for(lambda: (tab_by_index(start_index) or {}).get("url") == target, timeout=15)
        ok("球快捷搜索：搜索动作在当前标签打开（面板收起、草稿清空）",
           navigated is not None, tab_by_index(start_index) if start_index is not None else None)
        after_search = call("GET", "/agentball")
        ok("球快捷搜索：提交后面板收起且草稿清空",
           after_search.get("expanded") is False and after_search.get("quickSearch") == "",
           after_search)

        # 快捷搜索：空白输入不导航、不收起（由面板按钮禁用；桥端直接提交也不动作）。
        call("POST", "/agentball", {"mode": "quickSearch", "expanded": True, "quickSearch": "   "})
        before_blank = (tab_by_index(start_index) or {}).get("url")
        blank = call("POST", "/agentball", {"quickSearchAction": "search"})
        blank_after = call("GET", "/agentball")
        ok("球快捷搜索：空白输入不提交",
           blank.get("ok") is True
           and (tab_by_index(start_index) or {}).get("url") == before_blank
           and blank_after.get("expanded") is True, (blank, blank_after))

        # 快捷搜索：新标签打开。
        call("POST", "/agentball", {"mode": "quickSearch", "expanded": True})
        new_target = f"{base}/newtab-target?name=newtab"
        before_tabs = {int(t.get("index")) for t in state().get("tabs") or []}
        call("POST", "/agentball", {
            "quickSearch": new_target, "quickSearchAction": "newTab"})
        opened = wait_for(lambda: next(
            (t for t in state().get("tabs") or []
             if int(t.get("index")) not in before_tabs and t.get("url") == new_target),
            None), timeout=15)
        if opened:
            MARKERS["created"].append(opened.get("index"))
        ok("球快捷搜索：新标签动作打开新标签并导航",
           opened is not None, state().get("tabs"))
        ok("球快捷搜索：新标签提交后面板收起",
           call("GET", "/agentball").get("expanded") is False)

        # 快捷搜索：问智能体投递（无模型 Key 也会落用户消息）。
        marker = f"ball-quick-ask-{int(time.time() * 1000)}"
        call("POST", "/agentball", {
            "mode": "quickSearch", "expanded": True,
            "quickSearch": marker, "quickSearchAction": "ask"})
        sent = wait_for(lambda: any(
            m.get("role") == "user" and marker in str(m.get("content", ""))
            for m in (call("GET", "/agent/messages").get("messages") or [])), timeout=10)
        ok("球快捷搜索：问智能体把输入投递为 Agent 用户消息", sent is not None)
        ok("球快捷搜索：问智能体后面板收起",
           call("GET", "/agentball").get("expanded") is False)

        # 持久化：切到非缺省模式后隔离偏好域写入原始值。
        call("POST", "/agentball", {"mode": "commands", "expanded": False})
        persisted = wait_for(
            lambda: read_isolated_pref("agentBall.openMode") == "commands", timeout=5)
        ok("球打开形式：选择写入隔离偏好域 agentBall.openMode",
           persisted or read_isolated_pref("agentBall.openMode") == "commands",
           read_isolated_pref("agentBall.openMode"))
        ok("球打开形式：非法模式名不会写入偏好",
           call("POST", "/agentball", {"mode": "bogus"}).get("openMode") == "commands"
           and read_isolated_pref("agentBall.openMode") == "commands")
    finally:
        try:
            close_fixture_tabs()
        except Exception:
            pass
        try:
            internal_cleanup = MARKERS.get("internal") or {}
            if internal_cleanup.get("reused"):
                call("POST", "/navigate", {"url": "desire://newtab"})
            else:
                for tab in sorted(state().get("tabs") or [],
                                  key=lambda t: int(t.get("index", -1)), reverse=True):
                    if tab.get("url") == "desire://apidebug":
                        call("POST", "/close-tab", {"index": tab.get("index")})
        except Exception:
            pass
        try:
            call("POST", "/agentball", {
                "mode": was_mode, "enabled": was_enabled,
                "showsAll": False, "expanded": was_expanded,
                "quickSearch": ""})
        except Exception:
            pass
        server.shutdown()
        server.server_close()
    return finish()


if __name__ == "__main__":
    sys.exit(main())
