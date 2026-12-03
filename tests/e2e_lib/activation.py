"""会话激活自检（共享 helper，2026-11-19 终版）。

浏览器端点依赖 NSApp.isActive——后台自动化实例（用户在用别的 app）时
navigate 等静默失效、页面不加载（CI 教训的本地同源）。探针直接读桥
/state 的 isActive（最准；System Events frontmost 查询在该场景会误报）。
"""

import json
import subprocess
import urllib.request

# 显式禁代理：桥是 127.0.0.1，代理会拦本地回环。
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def is_app_active(base_url: str, timeout: int = 10) -> bool:
    """读桥 /state 的 isActive。桥不可达时抛网络异常（由调用方决定语义）。"""
    req = urllib.request.Request(base_url.rstrip("/") + "/state")
    with opener.open(req, timeout=timeout) as resp:
        return bool(json.loads(resp.read().decode()).get("isActive"))


def ensure_active(base_url: str, timeout: int = 10) -> None:
    """浏览器依赖用例的入口闸：非前台即抛 RuntimeError 并给恢复指引。"""
    if not is_app_active(base_url, timeout=timeout):
        raise RuntimeError(
            "激活自检失败：Desire 不在前台（isActive=false）——浏览器端点将静默失效。"
            "恢复：osascript -e 'tell application \"Desire\" to activate' 或点击 Desire 窗口后重试")


def activate_dev_instance():
    """把**桥所在的那个开发实例**切到前台（按路径激活）。

    安装版与开发版共用 bundle id `me.siwi.Desire`：用户开着安装版时
    `tell application "Desire" to activate` 会被 LaunchServices 解析到安装版，
    开发实例仍然 isActive=false（agent-eval 的教训）。这里先用 lsof 找到监听桥端口的
    进程，按它的 bundle 路径 `open -a`；找不到才退回按名字激活。
    """
    try:
        pid = subprocess.run(["lsof", "-nP", "-iTCP:8799", "-sTCP:LISTEN", "-t"],
                             capture_output=True, text=True, timeout=10).stdout.strip()
        command = ""
        if pid:
            command = subprocess.run(["ps", "-o", "command=", "-p", pid.splitlines()[0].strip()],
                                     capture_output=True, text=True, timeout=10).stdout
            marker = ".app/Contents/MacOS/"
            if marker in command:
                subprocess.run(["open", "-a", command.split(marker)[0] + ".app"],
                               capture_output=True, timeout=10)
                return
        subprocess.run(["osascript", "-e", 'tell application "Desire" to activate'],
                       capture_output=True, timeout=10)
    except Exception:
        pass
