#!/usr/bin/env python3
"""开发实例的唯一寻址入口 + 破坏性 E2E 的公共守卫。

2026-11-12 事故：回归套件运行期间，用户同时打开了 /Applications 的正式版——机器上
出现两个同名 Desire 实例，AppleScript/AX 的目标有歧义，两个实例还共用同一份用户数据。

2026-12-05 起**并存是常态**：用户日常开着正式版，测试起 Debug 构建（两者的 bundle id
自 v0.8.91 起不同：`me.siwi.Desire` / `me.siwi.Desire.debug`，偏好与数据天然分开）。
规矩只有三条：

- **只认开发实例**：按 bundle 路径区分——`/Applications/Desire.app/` 下的是正式版，其余
  （DerivedData 产物、/tmp 的发版冒烟包）是开发实例。正式版开着不拒绝。
- **按应用名字一律禁止**：`tell application "Desire"`、`pkill -x Desire`、取"第一个 Desire
  进程"都会同时命中两个实例，激活/退出/强杀可能落到正式版上。激活走 `open -a <bundle
  路径>`，退出走桥 `POST /app/quit`，强杀只对开发实例的 pid；重启一律带 `--data-dir`。
  `tests/check-instance-targeting.py`（在 `tests/run.sh` 里）盯着不许回潮。
- 测试绝不允许驱动/退出正式版：会退出/重启/强杀应用的 E2E 跑之前必须调用
  `guard_single_dev_instance()`；它还拒绝"桥开在正式版上"的运行。
"""

import atexit
import contextlib
import json
import os
import signal
import subprocess
import time
import urllib.parse
import urllib.request

INSTALLED_APP_MARKER = "/Applications/Desire.app/"
BASE = os.environ.get("DESIRE_BASE", "http://127.0.0.1:8799")

# 桥是 127.0.0.1，显式禁代理（系统代理会拦本地回环）。
_opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def _out(cmd) -> str:
    return subprocess.run(cmd, capture_output=True, text=True).stdout


def desire_pids() -> list[int]:
    """所有名为 Desire 的进程（正式版 + 开发构建都在内）。"""
    out = _out(["pgrep", "-x", "Desire"])
    return [int(x) for x in out.split()] if out.strip() else []


def process_bundle(pid: int) -> str:
    command = _out(["ps", "-o", "command=", "-p", str(pid)])
    marker = ".app/Contents/MacOS/"
    index = command.find(marker)
    return command[:index + len(".app")] if index > -1 else command


def process_command(pid: int) -> str:
    return _out(["ps", "-o", "command=", "-p", str(pid)])


def pids_with_data_dir(data_dir: str) -> list[int]:
    """命令行里带 `--data-dir=<data_dir>` 的进程——重启类套件靠它认回自己起的实例。"""
    return [p for p in desire_pids() if f"--data-dir={data_dir}" in process_command(p)]


def is_installed(pid: int) -> bool:
    # 2026-12-06 实测事故：marker 带尾斜杠、process_bundle 返回的路径不带，
    # `in` 永远为假——kill_dev_instances 把 /Applications 的正式版一起 SIGKILL 了。
    # 两边都去掉尾斜杠再比，别再依赖常量的写法。
    return process_bundle(pid).rstrip("/") == INSTALLED_APP_MARKER.rstrip("/")


def dev_instance_pids() -> list[int]:
    return [p for p in desire_pids() if not is_installed(p)]


def bridge_pid(base_url: str = BASE):
    """监听桥端口的进程；桥没起返回 None。"""
    port = urllib.parse.urlparse(base_url).port or 80
    out = _out(["lsof", "-nP", f"-iTCP:{port}", "-sTCP:LISTEN", "-t"])
    pids = [int(x) for x in out.split()]
    return pids[0] if pids else None


def dev_pid(base_url: str = BASE):
    """套件要驱动的那个开发实例：桥所在进程优先；桥在正式版上或没起时退到第一个
    开发实例，都没有返回 None。"""
    pid = bridge_pid(base_url)
    if pid is not None and not is_installed(pid):
        return pid
    pids = dev_instance_pids()
    return pids[0] if pids else None


def dev_bundle(base_url: str = BASE):
    pid = dev_pid(base_url)
    return process_bundle(pid) if pid else None


def state(base_url: str = BASE, timeout: int = 3):
    with _opener.open(base_url.rstrip("/") + "/state", timeout=timeout) as response:
        return json.load(response)


def wait_bridge(seconds: int = 30, base_url: str = BASE):
    deadline = time.time() + seconds
    while time.time() < deadline:
        try:
            current = state(base_url)
            if current.get("tabs") is not None:
                return current
        except Exception:
            pass
        time.sleep(0.5)
    return None


def instance_data_dir(base_url: str = BASE):
    """封闭实例的 data-dir（`/state.startup.dataDir`）；非封闭启动返回 None。"""
    try:
        return (state(base_url).get("startup") or {}).get("dataDir") or None
    except Exception:
        return None


def guard_single_dev_instance() -> bool:
    """返回 True = 可以继续；False = 打印原因并拒绝。

    正式版开着不算多实例（它不参与测试）；拒绝的只有两种：桥开在正式版上，
    或者同时有多个开发实例（桥的目标有歧义）。"""
    bridge = bridge_pid()
    if bridge is not None and is_installed(bridge):
        print("拒绝执行：桥开在用户已安装的正式版上（/Applications）——测试绝不允许驱动/退出它。"
              "请改用开发构建（tools/launch-hermetic.sh 起的实例）。")
        return False
    pids = dev_instance_pids()
    if len(pids) > 1:
        print(f"拒绝执行：检测到 {len(pids)} 个开发实例（{pids}），桥的目标有歧义——"
              "请只保留一个开发实例再跑。")
        return False
    return True


def _open_dev_bundle(base_url: str = BASE) -> bool:
    """LaunchServices 路径：按 bundle 路径 `open -a`（`borrow_foreground` 的退路）。

    找不到开发实例返回 False——**不退回按应用名字激活**（会点到用户开着的正式版）。"""
    bundle = dev_bundle(base_url)
    if not bundle:
        return False
    subprocess.run(["open", "-a", bundle], capture_output=True)
    return True


# ---------- 前台的借用与归还（v0.8.92 件 7） ----------
# 需要前台就占用、用完归还：不要求用户离席，也不全程占着。桥侧一直记着"上一个外部前台
# 应用"，release 时还给它——应用自己 activate 抢走的也算。桥 `POST /app/focus`。

_loan_depth = 0


def _post(path: str, body: dict, base_url: str = BASE, timeout: int = 6):
    request = urllib.request.Request(base_url.rstrip("/") + path, data=json.dumps(body).encode(),
                                     headers={"Content-Type": "application/json"})
    with _opener.open(request, timeout=timeout) as response:
        return json.load(response)


def focus_state(base_url: str = BASE) -> dict:
    """`/state.focus`：held / from / loans / lastLoanMs，以及没借却被激活的
    foregroundAllowed / strayActivations / strayUnreturned / maxStrayMs。"""
    return state(base_url).get("focus") or {}


def _wait_active(timeout: float, base_url: str) -> bool:
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            if state(base_url, timeout=2).get("isActive"):
                return True
        except Exception:
            pass
        time.sleep(0.1)
    return False


def borrow_foreground(base_url: str = BASE, timeout: float = 4.0) -> bool:
    """借用前台：桥记下用户当前的应用并激活开发实例。返回实例是否真的到了前台。
    每次借用都要配一次 `release_foreground()`（`with_foreground` 自动做，atexit 兜底，
    桥的 /app/quit 也会再还一次）。"""
    global _loan_depth
    try:
        _post("/app/focus", {"action": "borrow"}, base_url)
    except Exception:
        return False
    _loan_depth += 1
    if _wait_active(min(timeout, 1.5), base_url):
        return True
    # NSApp.activate 在别的应用正接收输入时会被系统忽略：退回 LaunchServices（按 bundle 路径）。
    if not _open_dev_bundle(base_url):
        return False
    return _wait_active(timeout, base_url)


def activate_dev_instance(base_url: str = BASE) -> bool:
    """把桥所在的开发实例切到前台——**借用**着，进程退出时兜底归还。

    v0.9.21 起走 `borrow_foreground`，不再直接 `open -a`：后台启动的封闭实例不借用就拿不住
    前台（应用侧守卫会立刻还回去），直接激活既留不住、也从不归还。返回实例是否真的到了
    前台；桥不在开发实例上返回 False，不退回按应用名字激活。"""
    return borrow_foreground(base_url)


def activate_dev_instance_without_loan(base_url: str = BASE) -> bool:
    """不借用、直接把开发实例切到前台（LaunchServices `open -a`）。**只给 focus-loan-e2e 用**：
    模拟一次不经借用的事件激活，验证"后台实例拿不住前台"。其余检查要前台一律借用。"""
    return _open_dev_bundle(base_url)


def release_foreground(base_url: str = BASE) -> bool:
    """归还前台：还给借用前的那个应用。没借就不还——别把用户从自己正在用的应用上拽走；
    嵌套借用只有最外层真正归还。"""
    global _loan_depth
    if _loan_depth == 0:
        return False
    _loan_depth -= 1
    if _loan_depth > 0:
        return True
    try:
        if not _post("/app/focus", {"action": "release"}, base_url).get("ok"):
            return False
    except Exception:
        return False
    # 目标应用的激活是异步的：等到实例真的离开前台再返回，调用方拿到的"已归还"是确定的。
    deadline = time.time() + 2
    while time.time() < deadline:
        try:
            if state(base_url, timeout=2).get("isActive") is False:
                return True
        except Exception:
            return True  # 桥已经不在了（实例退出），无可等待
        time.sleep(0.1)
    return False


@contextlib.contextmanager
def with_foreground(base_url: str = BASE):
    """包住真需要前台的那几步（新窗口成为 key 窗口、屏上像素），离开时归还。
    `yield` 给出是否真借到了——没借到的用例自己决定跳过还是失败。"""
    ok = borrow_foreground(base_url)
    try:
        yield ok
    finally:
        released = release_foreground(base_url)
        if ok and not released:
            print("△ with_foreground：归还后实例仍在前台（没有可归还的目标应用？）")


def _release_on_exit():
    # 脚本正常退出 / SIGTERM 时归还。被硬杀时这里不跑：桥的 /app/quit 退出前会再还一次。
    if _loan_depth > 0:
        try:
            release_foreground()
        except Exception:
            pass


atexit.register(_release_on_exit)


def quit_dev_instance(base_url: str = BASE, timeout: int = 20) -> bool:
    """经桥优雅退出开发实例（与 ⌘Q 同路径：先 flush 再退出），等到进程消失。"""
    pid = dev_pid(base_url)
    if pid is None:
        return True
    try:
        request = urllib.request.Request(base_url.rstrip("/") + "/app/quit", data=b"{}",
                                         headers={"Content-Type": "application/json"})
        with _opener.open(request, timeout=8):
            pass
    except Exception:
        pass
    deadline = time.time() + timeout
    while time.time() < deadline:
        if pid not in desire_pids():
            return True
        time.sleep(0.5)
    return pid not in desire_pids()


def kill_dev_instances(sig=signal.SIGKILL) -> list[int]:
    """只强杀开发实例，返回被杀的 pid。正式版不受影响。"""
    killed = []
    for pid in dev_instance_pids():
        try:
            os.kill(pid, sig)
            killed.append(pid)
        except ProcessLookupError:
            pass
    return killed


def launch_dev_instance(bundle: str, data_dir: str, base_url: str = BASE,
                        wait: int = 30, background: bool = True):
    """重启开发实例：必带 `--data-dir`（封闭存储与偏好），等桥就绪；失败返回 None。"""
    cmd = ["open"] + (["-g"] if background else []) + \
        [bundle, "--args", "--automation", f"--data-dir={data_dir}"]
    subprocess.run(cmd, capture_output=True)
    return wait_bridge(wait, base_url)
