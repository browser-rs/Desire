"""会话激活自检（共享 helper，2026-11-19 立；v0.8.92 件 6 改为只认开发实例）。

浏览器端点在未激活的实例上大多可用（2026-12-05 实测：导航 / JS / 新标签 / 截图 /
合成输入都即时）。`ensure_active` 仍是"这一步需要前台焦点"的入口闸——要 key 窗口的
步骤（新窗口成为投递目标、真实按键）在后台必然失败，与其静默失败不如明确报错。
探针读桥 /state 的 isActive（最准；System Events 的 frontmost 查询会误报）。

激活一律走 e2e_guard：按桥所在进程的 bundle 路径 `open -a`，不按应用名字——正式版与
开发构建同名，按名字会点到用户开着的正式版。
"""

import json
import os
import sys
import urllib.request

_TESTS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
if _TESTS not in sys.path:
    sys.path.insert(0, _TESTS)

from e2e_guard import activate_dev_instance as _activate_by_path  # noqa: E402

# 显式禁代理：桥是 127.0.0.1，代理会拦本地回环。
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def is_app_active(base_url: str, timeout: int = 10) -> bool:
    """读桥 /state 的 isActive。桥不可达时抛网络异常（由调用方决定语义）。"""
    req = urllib.request.Request(base_url.rstrip("/") + "/state")
    with opener.open(req, timeout=timeout) as resp:
        return bool(json.loads(resp.read().decode()).get("isActive"))


def ensure_active(base_url: str, timeout: int = 10) -> None:
    """依赖前台焦点的步骤的入口闸：非前台即抛 RuntimeError 并给恢复指引。"""
    if not is_app_active(base_url, timeout=timeout):
        raise RuntimeError(
            "激活自检失败：Desire 不在前台（isActive=false）——需要 key 窗口的步骤将失败。"
            "恢复：tools/launch-hermetic.sh --activate 重启实例后重试")


def activate_dev_instance(base_url: str = "http://127.0.0.1:8799") -> bool:
    """把**桥所在的那个开发实例**切到前台（按 bundle 路径激活）。

    正式版与开发构建同名，按应用名字激活会落到用户开着的正式版上。桥不在开发实例上
    时返回 False，不退回按名字激活。"""
    return _activate_by_path(base_url)
