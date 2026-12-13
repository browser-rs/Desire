#!/usr/bin/env python3
"""按改动定向（v0.8.92 件 8）：只跑「改动面 → 检查」登记表（tests/targeted.json）里点名的检查。

    bash tests/run-targeted.sh <area…> [--reuse] [--keep] [--no-activate]
    bash tests/run-targeted.sh --list          看全部改动面

- 默认先起一个**全新的封闭实例**（干净基线，默认拉到前台——浏览器类检查在后台实例上
  跑不了；`--no-activate` 后台起），跑完经桥退出并清理临时目录与隔离偏好域。
- `--reuse`：桥上已经是一个封闭实例就复用，不重启；`--keep`：跑完留着实例与数据。
- 标 `instance: self` 的检查自己起实例（perf-probe、run-190、imagepro），运行器不代起。
- 任一检查非零退出（或超时）→ 总退出码 1。每项检查的耗时在汇总里。
- **退出码 3 = 环境不具备而跳过**（屏幕锁定、实例不在前台、没有辅助功能权限……）：汇总里
  显示「－」，不计失败，**也不代表通过**——需要时解锁 / 满足条件后重跑（用户 2026-12-13：
  测试必须全自动，不许附"别锁屏 / 守在窗口前"的前提，环境不具备就如实跳过）。

为什么：190 全量约 15 分钟，多数用例与单次迭代无关，失败也定位不到改动上
（用户 2026-12-05 定调：按改动做定向检查，全量只在点名时跑）。
"""

import argparse
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tests"))

from e2e_guard import (borrow_foreground, bridge_pid, instance_data_dir, is_installed,  # noqa: E402
                      quit_dev_instance, release_foreground, wait_bridge)

REGISTRY = ROOT / "tests" / "targeted.json"
DEFAULT_TIMEOUT = 900


def load_areas() -> dict:
    return json.loads(REGISTRY.read_text(encoding="utf-8"))["areas"]


def normalize(check) -> dict:
    return check if isinstance(check, dict) else {"run": list(check)}


# 本仓库测试脚本的假端点 / 夹具服务。测试脚本被硬杀（超时）时它们会被托孤给 launchd，
# 脚本自己的 atexit 清理不跑——2026-12-05 实测两个遗留进程（一个活了一天多）。
# 单靠 "fake_" 扫不到 agent-eval 的夹具（文件名是 eval-fixture.py / fixture.py）。
FIXTURE_PATTERN = re.compile(r"(\.eval-fixture/|fake_[A-Za-z0-9_]*\.py|/tmp/desire-[^ ]*/[^ ]*fixture\.py)")


def sweep_orphan_fixtures() -> int:
    listing = subprocess.run(["pgrep", "-fl", "ython"], capture_output=True, text=True).stdout
    killed = 0
    for line in listing.splitlines():
        pid, _, command = line.partition(" ")
        if "run-targeted" in command or not FIXTURE_PATTERN.search(command):
            continue
        if subprocess.run(["kill", pid], capture_output=True).returncode == 0:
            killed += 1
            print(f"  清掉遗留的夹具进程 {pid}: {command[-90:]}")
    return killed


def hermetic_instance_up() -> bool:
    pid = bridge_pid()
    return pid is not None and not is_installed(pid) and bool(instance_data_dir())


def main() -> int:
    parser = argparse.ArgumentParser(prog="run-targeted", description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("areas", nargs="*")
    parser.add_argument("--list", action="store_true", help="列出全部改动面")
    parser.add_argument("--reuse", action="store_true", help="复用已在跑的封闭实例")
    parser.add_argument("--keep", action="store_true", help="跑完留着实例与数据")
    parser.add_argument("--no-activate", action="store_true",
                        help="新实例后台起（默认拉到前台：浏览器类检查需要实例在前台）")
    args = parser.parse_args()

    areas = load_areas()
    if args.list:
        for name, entry in areas.items():
            print(f"{name:18s} {entry['what']}")
            for check in entry["checks"]:
                print(f"{'':18s}   $ {' '.join(normalize(check)['run'])}")
        return 0
    unknown = [name for name in args.areas if name not in areas]
    if not args.areas or unknown:
        print("用法：bash tests/run-targeted.sh <area…> [--reuse] [--keep]；--list 看全部")
        for name in unknown:
            print(f"  未知改动面：{name}")
        return 2

    checks = [(name, normalize(check)) for name in args.areas for check in areas[name]["checks"]]
    launched_dir = None
    try:
        if any(check.get("instance", "hermetic") == "hermetic" for _, check in checks):
            if args.reuse and hermetic_instance_up():
                print(f"复用在跑的封闭实例（{instance_data_dir()}）")
            else:
                if bridge_pid() is not None:
                    quit_dev_instance()
                # 默认拉到前台：浏览器类检查在后台实例上跑不了（navigate 不加载、新窗口成不了
                # key 窗口）；用完即退出，焦点还给用户——占用一下是可接受的，不要求用户离席。
                launch = subprocess.run(
                    ["bash", "tools/launch-hermetic.sh", "--fresh"]
                    + ([] if args.no_activate else ["--activate"]),
                    capture_output=True, text=True)
                launched_dir = next((line.split(":", 1)[1].strip()
                                     for line in launch.stdout.splitlines()
                                     if line.startswith("dataDir:")), None)
                if wait_bridge(40) is None:
                    print("✗ 封闭实例没起来（tools/launch-hermetic.sh --fresh）")
                    print(launch.stdout[-600:], launch.stderr[-600:])
                    return 1
                if not args.no_activate:
                    # 已在前台：向桥记一笔借用，收尾时才会把前台还给用户原来的应用
                    # （v0.8.92 件 7）。
                    borrow_foreground()

        results = []
        for area, check in checks:
            command = check["run"]
            print(f"\n━━ [{area}] $ {' '.join(command)}", flush=True)
            started = time.time()
            # 超时先 SIGTERM（让脚本的 atexit 收掉自己起的假端点），等不到再硬杀。
            proc = subprocess.Popen(command, cwd=ROOT,
                                    env=dict(os.environ, **check.get("env", {})))
            try:
                code = proc.wait(timeout=check.get("timeout", DEFAULT_TIMEOUT))
            except subprocess.TimeoutExpired:
                proc.terminate()
                try:
                    proc.wait(timeout=15)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait()
                code = "超时"
            results.append((area, " ".join(command), code, time.time() - started))

        print("\n━━ 定向检查汇总")
        for area, command, code, seconds in results:
            mark = "✓" if code == 0 else ("－" if code == 3 else "✗")
            print(f"  {mark} [{area}] {command}  ({code}，{seconds:.0f}s)")
        if any(code == 3 for _, _, code, _ in results):
            print("  － = 环境不具备而跳过（退出码 3）：不计失败，也不代表通过")
        return 0 if all(code in (0, 3) for _, _, code, _ in results) else 1
    finally:
        sweep_orphan_fixtures()
        release_foreground()
        if launched_dir and not args.keep:
            quit_dev_instance()
            shutil.rmtree(launched_dir, ignore_errors=True)
            # cfprefsd 可能在实例退出后再落一个空壳域：稍等后重删一次。
            for attempt in range(2):
                subprocess.run(["defaults", "delete", "me.siwi.Desire.automation"],
                               capture_output=True)
                time.sleep(1)


if __name__ == "__main__":
    sys.exit(main())
