#!/usr/bin/env python3
"""前台借用-归还的闭环（v0.8.92 件 7）。

实例在**后台**启动（不 `--activate`），然后：
  没借就还 → 不动用户当前的应用 ｜ 没借却被激活 → 实例自己立刻让出前台（v0.9.21）｜
  borrow → 实例到前台、/state.focus.held、守卫不来打扰 ｜
  release → 归还给借用前的应用、时长落日志 ｜ with_foreground() 进出配对 ｜
  桥退出时自己归还。

会借用前台两次、各一两秒，另有一次"没借却被激活"（零点几秒就让出）：需要占用就占用、
用完归还，不要求用户离席。只认开发实例（tools/launch-hermetic.sh + 桥），不碰安装版。

用法：python3 tests/focus-loan-e2e.py [--keep]
"""

import argparse
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tests"))

from e2e_guard import (  # noqa: E402
    BASE, activate_dev_instance_without_loan, borrow_foreground, focus_state,
    guard_single_dev_instance, instance_data_dir, quit_dev_instance, release_foreground, state,
    wait_bridge, with_foreground,
)

LOG_PREDICATE = 'subsystem == "me.siwi.Desire" AND category == "focus"'


def frontmost_bundle() -> str:
    """当前前台应用的 bundle id（只读）。走 LaunchServices 的 `lsappinfo`：不需要辅助功能
    权限，也不像 System Events 那样在锁屏 / 无前台时报"无效的索引"。"""
    asn = subprocess.run(["lsappinfo", "front"], capture_output=True, text=True).stdout.strip()
    if not asn:
        return ""
    info = subprocess.run(["lsappinfo", "info", "-only", "bundleid", asn],
                          capture_output=True, text=True).stdout
    # 形如 CFBundleIdentifier="com.apple.Terminal"
    return info.split('"')[1] if '"' in info else info.strip()


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep", action="store_true", help="keep the data dir for debugging")
    args = parser.parse_args()
    if not guard_single_dev_instance():
        return 2

    checks = []

    def check(name, condition, detail=""):
        checks.append((name, bool(condition)))
        print(("✓ " if condition else "✗ ") + name + (f"  {detail}" if detail and not condition else ""))

    data_dir = tempfile.mkdtemp(prefix="desire-focus-")
    launched = False
    try:
        subprocess.run(["bash", str(ROOT / "tools/launch-hermetic.sh"), data_dir],
                       check=True, stdout=subprocess.DEVNULL)
        launched = True
        current = wait_bridge(40)
        check("实例在后台起来了", current is not None and instance_data_dir() == data_dir)
        check("后台启动：实例不在前台", current is not None and current.get("isActive") is False,
              str(current and current.get("isActive")))

        # 桥自己就得知道用户在哪个应用里（启动器 --activate 拉到前台的路径不经过借用）
        before = frontmost_bundle()
        deadline = time.time() + 6
        while time.time() < deadline and focus_state().get("from") != before:
            time.sleep(0.3)
        check("后台启动：没借用时桥也已记下用户当前的应用（采样）", focus_state().get("from") == before,
              f"{focus_state().get('from')} vs {before}")

        # 没借就还：不还，别把用户从自己正在用的应用上拽走
        idle = state(BASE).get("focus") or {}
        check("/state.focus：初始未持有、0 次", idle.get("held") is False and idle.get("loans") == 0, str(idle))
        released = subprocess.run(
            ["curl", "-s", "--noproxy", "*", "--max-time", "5", "-X", "POST",
             BASE + "/app/focus", "-H", "Content-Type: application/json", "-d", '{"action":"release"}'],
            capture_output=True, text=True).stdout
        try:
            released_json = json.loads(released)
        except Exception:
            released_json = {}
        check("没借就还：不报错、不归还任何应用",
              released_json.get("held") is False and released_json.get("returnedTo") == "" and released_json.get("ok") is True,
              released)
        time.sleep(0.8)
        check("没借就还：前台没被改动", frontmost_bundle() == before, f"{frontmost_bundle()} vs {before}")

        # 没借却被激活（v0.9.21）：后台实例拿不住前台。真实来源是 AppKit 偶发的自我激活
        # （经无障碍按下按钮、弹出对话框时）和用户点了实例窗口，这里走 LaunchServices 模拟一次
        # （`NSApp.activate` 在用户正在输入时会被系统忽略——第一版用 DEBUG 桥调它，没激活成）。
        guard = focus_state()
        check("后台启动：实例声明自己不该留在前台", guard.get("foregroundAllowed") is False, str(guard))
        strays_before = guard.get("strayActivations") or 0
        check("模拟激活：找到了开发实例", activate_dev_instance_without_loan())
        # 激活是异步的：先等它真的到过前台（没到过 = 系统忽略了这次激活，后面无从验证）。
        # 守卫还得很快，可能两次采样之间已经还回去了——计数变了也算到过。
        started = time.time()
        arrived = False
        while time.time() - started < 2.0:
            if state(BASE, timeout=2).get("isActive") is True:
                arrived = True
                break
            if (focus_state().get("strayActivations") or 0) > strays_before:
                arrived = True
                break
            time.sleep(0.03)
        check("没借却被激活：激活真的发生了", arrived)
        while time.time() - started < 4.0 and state(BASE, timeout=2).get("isActive") is not False:
            time.sleep(0.03)
        stray = focus_state()
        longest = stray.get("maxStrayMs")
        strays_after = stray.get("strayActivations")
        check("没借却被激活：实例立刻让出前台（最长一次占用 < 1 秒）",
              state(BASE).get("isActive") is False and strays_after == strays_before + 1
              and stray.get("strayUnreturned") in (None, 0) and isinstance(longest, int) and longest < 1000,
              str(stray))
        check("没借却被激活：前台回到用户原来的应用", frontmost_bundle() == before,
              f"{frontmost_bundle()} vs {before}")

        # 借用 → 归还
        started = time.time()
        check("borrow：实例到了前台", borrow_foreground())
        check("借用中：/state.focus.held", focus_state().get("held") is True and focus_state().get("loans") == 1,
              str(focus_state()))
        time.sleep(1.2)
        # 借用期间守卫不来打扰：1.2 秒后仍在前台，意外占用的计数没有变。
        check("借用中：没被前台守卫归还", state(BASE).get("isActive") is True
              and focus_state().get("strayActivations") == strays_after, str(focus_state()))
        check("release：归还成功", release_foreground())
        held_for = (time.time() - started) * 1000
        after = focus_state()
        check("归还后：不再持有、记下了这次时长", after.get("held") is False and isinstance(after.get("lastLoanMs"), int)
              and after.get("lastLoanMs", 0) <= held_for, str(after))
        deadline = time.time() + 4
        while time.time() < deadline and frontmost_bundle() != before:
            time.sleep(0.2)
        check("归还后：前台回到借用前的应用", frontmost_bundle() == before,
              f"{frontmost_bundle()} vs {before}（应还到 {after.get('from')}）")

        # 套件侧的配对写法
        inside = None
        with with_foreground() as ok:
            inside = ok
            check("with_foreground：块内到前台", ok and state(BASE).get("isActive") is True)
        check("with_foreground：块外已归还", focus_state().get("held") is False and state(BASE).get("isActive") is False)
        _ = inside
        check("借用-归还不计入意外占用", focus_state().get("strayActivations") == strays_after,
              str(focus_state()))

        # 每次借用的时长落日志
        log = subprocess.run(["/usr/bin/log", "show", "--last", "3m", "--info",
                              "--predicate", LOG_PREDICATE, "--style", "compact"],
                             capture_output=True, text=True).stdout
        returned = [line for line in log.splitlines() if "focus returned after" in line]
        check("日志：两次归还都记了时长与归还对象", len(returned) >= 2 and all(" ms to " in line for line in returned),
              "\n".join(returned[-4:]))
        strays = [line for line in log.splitlines() if "stray foreground returned after" in line]
        check("日志：意外占用也记了时长与归还对象", bool(strays) and all(" ms; target: " in line for line in strays),
              "\n".join(strays[-2:]))

        # 持有中直接退出：桥在退出前归还（这里故意不在脚本侧 release）
        check("借用中准备退出", borrow_foreground())
        quit_dev_instance()
        launched = False
    finally:
        if launched:
            release_foreground()
            quit_dev_instance()
        if not args.keep:
            shutil.rmtree(data_dir, ignore_errors=True)

    deadline = time.time() + 4
    while time.time() < deadline and frontmost_bundle() != before:
        time.sleep(0.2)
    check("实例退出后：前台不是遗留在别处（回到借用前的应用）", frontmost_bundle() == before,
          f"{frontmost_bundle()} vs {before}")
    log = subprocess.run(["/usr/bin/log", "show", "--last", "3m", "--info",
                          "--predicate", LOG_PREDICATE, "--style", "compact"],
                         capture_output=True, text=True).stdout
    check("日志：桥退出时把持有中的借用还了", "focus returned after" in log and log.count("focus returned after") >= 3,
          "\n".join(line for line in log.splitlines() if "focus returned" in line)[-300:])

    failed = [name for name, ok in checks if not ok]
    print(f"\n前台借用-归还 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for name in failed:
        print("  ✗", name)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
