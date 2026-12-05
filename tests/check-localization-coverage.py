#!/usr/bin/env python3
"""本地化覆盖闸（v0.8.95 件 5）。

两个规则，进 tests/run.sh：

1. **被源码逐字引用的键必须三语齐全**（en / zh-Hans / zh-Hant，状态 translated）。
   漏翻的键在中文界面会显示英文（v0.8.95 实测 226 条），新增键当场拦下。
2. **stale 键必须仍被源码引用**。Xcode 的 stale 标记对动态用法不可靠，所以不要求
   stale 为零；但"标了 stale 又哪都找不到"的键是死键，必须删（v0.8.95 删了 314 条）。
"""

import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
APP = ROOT / "apps/macos/Desire"
CATALOG = APP / "Localizable.xcstrings"
CJK = re.compile(r"[\u3400-\u9fff]")


def escape(key: str) -> str:
    return key.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def main() -> int:
    catalog = json.loads(CATALOG.read_text(encoding="utf-8"))
    strings = catalog["strings"]
    blob = "\n".join(p.read_text(encoding="utf-8", errors="replace") for p in APP.rglob("*.swift"))

    def referenced(key: str) -> bool:
        return ('"' + escape(key) + '"') in blob

    missing = []
    for key, entry in strings.items():
        if not referenced(key):
            continue
        locs = entry.get("localizations") or {}
        # 源语言是 en：英文键的"英文值"就是键本身，Xcode 不会写 en 条目；
        # 只有中文键才需要显式 en 译文。
        langs = ("zh-Hans", "zh-Hant") if not CJK.search(key) else ("en", "zh-Hans", "zh-Hant")
        for lang in langs:
            unit = (locs.get(lang) or {}).get("stringUnit") or {}
            # 空字符串是合法值（键 ""），只要求条目存在且状态为 translated。
            if unit.get("state") != "translated" or "value" not in unit:
                missing.append((key, lang))
                break

    dead_stale = [key for key, entry in strings.items()
                  if entry.get("extractionState") == "stale" and not referenced(key)]

    if missing or dead_stale:
        print(f"本地化覆盖：{len(missing)} 条缺译文，{len(dead_stale)} 条死 stale 键")
        for key, lang in missing[:20]:
            print(f"  缺 {lang}: {key[:100]!r}")
        for key in dead_stale[:20]:
            print(f"  死键: {key[:100]!r}")
        return 1
    print(f"本地化覆盖：{len(strings)} 个键，引用键三语齐全，无死键")
    return 0


if __name__ == "__main__":
    sys.exit(main())
