#!/usr/bin/env python3
"""实例寻址对账（v0.8.92 件 6，接进 tests/run.sh）。

正式版与开发构建同名（都叫 Desire）：按应用名字寻址会同时命中两个实例，激活 / 退出 /
强杀可能落到用户开着的正式版上。tests/ 与 tools/ 里的**可执行代码**不许出现：

- 按应用名字发的 AppleScript（`tell application "Desire"` / `app "Desire"`）；
- `pgrep` / `pkill` 带 `-x Desire`（同时命中正式版与开发构建）。

唯一例外是 tests/e2e_guard.py——它按 bundle 路径区分实例，`pgrep -x Desire` 是分类入口。
一切寻址走它：`activate_dev_instance()` / `quit_dev_instance()` / `kill_dev_instances()` /
`launch_dev_instance()`（重启必带 --data-dir）。

用法：python3 tests/check-instance-targeting.py    （有问题 exit 1 并逐条列出）
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
ALLOW = {
    ROOT / "tests" / "e2e_guard.py",
    pathlib.Path(__file__).resolve(),
}
PATTERNS = [
    (re.compile(r"""(?:tell\s+application|app)\s+"Desire\""""), "AppleScript 按应用名字寻址"),
    (re.compile(r"""-x[^\n]{0,8}Desire"""), "pgrep/pkill -x Desire（同时命中正式版与开发构建）"),
]


def main() -> int:
    problems = []
    for folder in ("tests", "tools", "scripts"):
        for path in sorted((ROOT / folder).rglob("*")):
            if not path.is_file() or path.suffix not in (".py", ".sh", ".swift"):
                continue
            if path in ALLOW:
                continue
            for number, line in enumerate(
                    path.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
                if line.lstrip().startswith("#"):
                    continue
                for pattern, why in PATTERNS:
                    if pattern.search(line):
                        problems.append(f"{path.relative_to(ROOT)}:{number}: {why}: {line.strip()[:90]}")
    if problems:
        print(f"实例寻址：{len(problems)} 处按应用名字寻址——改走 tests/e2e_guard.py：")
        for item in problems:
            print("  " + item)
        return 1
    print("实例寻址：tests/ / tools/ / scripts/ 无按应用名字的激活/退出/强杀（只认开发实例）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
