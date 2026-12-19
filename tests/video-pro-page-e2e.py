#!/usr/bin/env python3
"""VideoPro 独立全屏页路由 E2E：desire://videopro 直达 + 工具箱旧入口重定向。

验证内置页 internalPage=videopro、toolsPage=false、编辑器会话就绪；不联网不占前台。
"""
import pathlib
import sys
import time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, ok, require_hermetic, finish


def wait_tab(predicate, timeout=8.0):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        tabs = call("GET", "/state").get("tabs") or []
        for tab in tabs:
            if predicate(tab):
                return tab
        last = tabs
        time.sleep(0.15)
    return last


def wait_video_ready(timeout=8.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        state = call("POST", "/video/edit", {"action": "state"})
        if state.get("ok") is True:
            return state
        time.sleep(0.2)
    return {}


def main():
    if not require_hermetic():
        return 3

    call("POST", "/new-tab", {"url": "desire://videopro"})
    tab = wait_tab(lambda t: t.get("internalPage") == "videopro")
    ok("VideoPro 独立全屏页：desire://videopro 直达",
       isinstance(tab, dict) and tab.get("url") == "desire://videopro"
       and tab.get("internalPage") == "videopro" and tab.get("toolsPage") is False,
       tab)
    ready = wait_video_ready()
    ok("VideoPro 独立全屏页：编辑器会话已登记", ready.get("ok") is True, ready)

    call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
    legacy = wait_tab(lambda t: t.get("url") == "desire://tools/videoEditor"
                      and t.get("internalPage") == "videopro")
    ok("VideoPro 工具箱旧入口重定向为独立全屏页（保留兼容 URL、不嵌工具箱）",
       isinstance(legacy, dict) and legacy.get("internalPage") == "videopro"
       and legacy.get("toolsPage") is False,
       legacy)
    ready2 = wait_video_ready()
    ok("VideoPro 旧入口重定向后编辑器仍可用", ready2.get("ok") is True, ready2)
    try:
        call("POST", "/video/edit", {"action": "new"})
    except Exception:
        pass
    return finish()


if __name__ == "__main__":
    sys.exit(main())
