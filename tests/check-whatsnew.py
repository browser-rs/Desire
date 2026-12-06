#!/usr/bin/env python3
"""What's New 闸门（v0.8.98）：按版本结构化 + 发版必更。

- 结构：版本号唯一、按新→旧排列、每条至少 3 条亮点。
- 发版：`--require X.Y.Z` 时该版本必须存在（release.sh 在 bump 后调用）。

解析对象是 WhatsNewCatalog.swift（纯 Swift 源码，无外部依赖）：按
`.init(version: "` 切块，块内数 `.init(icon:`。
"""
import sys
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[1]
CATALOG = ROOT / "apps/macos/Desire/Features/WhatsNew/WhatsNewCatalog.swift"


def main() -> int:
    text = CATALOG.read_text(encoding="utf-8")
    chunks = text.split('.init(version: "')[1:]
    releases = []
    for chunk in chunks:
        version = chunk.split('"', 1)[0]
        highlights = chunk.count(".init(icon:")
        releases.append((version, highlights))
    require = None
    args = sys.argv[1:]
    if "--require" in args:
        index = args.index("--require")
        require = args[index + 1] if index + 1 < len(args) else ""
    problems = []
    if not releases:
        problems.append("没有任何版本记录")
    seen = set()
    for version, count in releases:
        if version in seen:
            problems.append(f"版本重复: {version}")
        seen.add(version)
        if count < 3:
            problems.append(f"{version} 只有 {count} 条亮点（至少 3）")

    def key(value):
        return tuple(int(part) for part in value.split("."))

    for newer, older in zip(releases, releases[1:]):
        if key(newer[0]) <= key(older[0]):
            problems.append(f"顺序错误: {newer[0]} 应排在 {older[0]} 之前")
    if require and require not in seen:
        problems.append(f"缺少本次发布 {require} 的亮点记录")
    if problems:
        print("What's New 检查失败：")
        for problem in problems:
            print("  -", problem)
        return 1
    suffix = f"，包含 {require}" if require else ""
    print(f"What's New：{len(releases)} 个版本记录，最新 {releases[0][0]}，结构正常{suffix}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
