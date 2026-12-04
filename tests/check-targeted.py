#!/usr/bin/env python3
"""定向检查登记表对账（v0.8.92 件 8，接进 tests/run.sh）。

`tests/targeted.json` 把「改动面 → 检查」登记下来，`bash tests/run-targeted.sh <area…>` 照它
跑。登记表写错（脚本路径不存在、节名/用例号写错、--muscle 指到没有的块）只会在要用的时候
才哑——这里静态校验：

- 每个改动面有非空的 `what` 与 `checks`；
- 检查命令里的脚本路径存在；`instance` 只能是 hermetic / self；`timeout` 是正整数；
- `tests/capture-e2e.py` / `tests/imagepro-e2e.py` 的节名、`tests/video-pro-e2e.py` 的节名
  必须在脚本自己的节清单里；
- `tests/execution-e2e.py --muscle` 的块号必须真的存在；
- `tests/agent-eval.py --only` 的用例号必须在 agent-eval.py 里有定义。

用法：python3 tests/check-targeted.py    （有问题 exit 1 并逐条列出）
"""

import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
TESTS = ROOT / "tests"


def block(source: str, head: str) -> str:
    """`head`（如 `CASES = [`）到第一个顶格闭合符之间的正文。"""
    start = source.find(head)
    if start < 0:
        return ""
    closer = "]" if head.endswith("[") else "}"
    end = source.find("\n" + closer, start)
    return source[start:] if end < 0 else source[start:end]


def defined_case_ids() -> set[str]:
    # CASES = [("E69 capture-contract（…）", case_capture_contract), …]：用例号是名字的首词
    cases = block((TESTS / "agent-eval.py").read_text(encoding="utf-8"), "CASES = [")
    return set(re.findall(r"\(\s*[\"'](E\d+)\b", cases))


def main() -> int:
    problems = []
    data = json.loads((TESTS / "targeted.json").read_text(encoding="utf-8"))
    areas = data.get("areas") or {}
    if not areas:
        problems.append("targeted.json: 没有 areas")
    for name, entry in areas.items():
        if not isinstance(entry.get("what"), str) or not entry["what"].strip():
            problems.append(f"{name}: 缺 what")
        checks = entry.get("checks")
        if not isinstance(checks, list) or not checks:
            problems.append(f"{name}: 没有 checks")
            continue
        for check in checks:
            check = check if isinstance(check, dict) else {"run": check}
            command = check.get("run")
            if not isinstance(command, list) or len(command) < 2:
                problems.append(f"{name}: run 不是命令数组: {check!r}")
                continue
            if check.get("instance", "hermetic") not in ("hermetic", "self"):
                problems.append(f"{name}: instance 只能是 hermetic / self")
            timeout = check.get("timeout", 900)
            if not isinstance(timeout, int) or timeout <= 0:
                problems.append(f"{name}: timeout 必须是正整数")
            script = next((part for part in command[1:] if part.startswith("tests/")), None)
            if script is None:
                problems.append(f"{name}: 命令里没有 tests/ 下的脚本: {' '.join(command)}")
                continue
            path = ROOT / script
            if not path.is_file():
                problems.append(f"{name}: 脚本不存在: {script}")
                continue
            source = path.read_text(encoding="utf-8")
            args = command[command.index(script) + 1:]

            def flag(value):
                return args[args.index(value) + 1] if value in args and args.index(value) + 1 < len(args) else None

            # capture / video-pro：`if SECTION in ("all", "fullpage"):` 或 `if SECTION == "x":`
            if script.endswith(("capture-e2e.py", "video-pro-e2e.py")):
                section = args[0] if args and not args[0].startswith("-") else None
                if section and section != "all" and not re.search(
                        r"SECTION\s+(?:==|in\b)[^\n]*[\"']" + re.escape(section) + r"[\"']", source):
                    problems.append(f"{name}: {script} 没有节 {section!r}")
            # imagepro：SECTIONS = {"tools": section_tools, …}
            if script.endswith("imagepro-e2e.py"):
                section = flag("--section")
                if section and section != "all" and not re.search(
                        r"[\"']" + re.escape(section) + r"[\"']\s*:", block(source, "SECTIONS = {")):
                    problems.append(f"{name}: imagepro-e2e.py 没有节 {section!r}")
            if script.endswith("execution-e2e.py"):
                raw = flag("--muscle")
                if raw:
                    blocks = {int(m) for m in re.findall(r"^        # ── MUSCLE(\d+)", source, re.M)}
                    for token in raw.split(","):
                        number = token.strip().upper().lstrip("M")
                        if not number.isdigit() or int(number) not in blocks:
                            problems.append(f"{name}: execution-e2e.py 没有块 {token!r}")
            if script.endswith("agent-eval.py"):
                raw = flag("--only")
                if raw:
                    known = defined_case_ids()
                    for token in raw.split(","):
                        if token.strip() not in known:
                            problems.append(f"{name}: agent-eval.py 没有用例 {token!r}")
    if problems:
        print(f"定向检查登记表：{len(problems)} 处问题：")
        for item in problems:
            print("  " + item)
        return 1
    print(f"定向检查登记表：{len(areas)} 个改动面，引用全部有效")
    return 0


if __name__ == "__main__":
    sys.exit(main())
