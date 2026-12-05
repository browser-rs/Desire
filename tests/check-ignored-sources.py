#!/usr/bin/env python3
"""被 .gitignore 忽略的源文件（v0.8.92 件 1 踩到）。

`.gitignore` 里的 `credentials*` 本意是忽略密钥文件，但 macOS 上 git 大小写不敏感，
`CredentialSync.swift` 不区分大小写正好是 credentials + ync，被它静默命中：本地构建正常、harness 也跑得过，提交后
别人（和 CI）却找不到这个文件。这里把 apps/ crates/ tests/ tools/ scripts/ 下的源文件
逐个交给 `git check-ignore`，凡未跟踪且被忽略的一律报出并带命中规则。

用法：python3 tests/check-ignored-sources.py
"""
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
PATTERNS = ("apps/**/*.swift", "crates/**/*.rs", "crates/**/*.sql", "tests/**/*.swift",
            "tests/**/*.py", "tools/**/*.swift", "tools/**/*.py", "scripts/**/*.sh",
            "apps/**/*.xcstrings", "docker/*")


def main() -> int:
    tracked = set(subprocess.run(["git", "ls-files"], cwd=ROOT, capture_output=True,
                                 text=True, check=True).stdout.splitlines())
    candidates = sorted({str(path.relative_to(ROOT)) for pattern in PATTERNS
                         for path in ROOT.glob(pattern) if path.is_file()})
    untracked = [path for path in candidates if path not in tracked]
    ignored = []
    if untracked:
        probe = subprocess.run(["git", "check-ignore", "--stdin", "-v"], cwd=ROOT,
                               input="\n".join(untracked), capture_output=True, text=True)
        # 输出每行：<规则文件>:<行>:<规则>\t<路径>
        ignored = [line.split("\t", 1)[1] for line in probe.stdout.splitlines() if "\t" in line]
    if ignored:
        print(f"✗ {len(ignored)} 个源文件被 .gitignore 忽略，提交后会缺失：")
        for path in ignored:
            rule = subprocess.run(["git", "check-ignore", "-v", path], cwd=ROOT,
                                  capture_output=True, text=True).stdout.split("\t")[0]
            print(f"  {path}   ← {rule}")
        print("  改文件名，或给规则加路径限定（如 /credentials*）。")
        return 1
    print(f"忽略规则检查：{len(candidates)} 个源文件，没有被 .gitignore 命中的未跟踪文件")
    return 0


if __name__ == "__main__":
    sys.exit(main())
