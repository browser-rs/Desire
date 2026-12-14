#!/usr/bin/env python3
r"""本地化覆盖闸（v0.8.95 件 5；v0.9.19 F5 补盲）。

三个规则，进 tests/run.sh：

1. **被源码引用的键必须三语齐全**（en / zh-Hans / zh-Hant，状态 translated）。
   插值键按**骨架**匹配：目录里的 `%lld`/`%@`/`%.1f` 占位符对应源码里的
   `\(...)` 插值（例如 "Deleted %lld" ↔ "Deleted \(count)"）——v0.8.95 的
   闸门只认逐字引用，662 个插值键从未检查，其中 149 个缺中文。
2. **Text/Button/Label 里的字面量必须在目录里**（v0.9.19 F5）：漏键在中文界面
   直接显示英文。只检查"像界面文案"的字面量（含中文，或含空格且 ≥4 字符），
   跳过 SF Symbol 名/URL/单位示例，避免误报；插值字面量交给规则 1（Xcode 提取）。
3. **stale 键必须仍被源码引用**。Xcode 的 stale 标记对动态用法不可靠，所以不要求
   stale 为零；但"标了 stale 又哪都找不到"的键是死键，必须删。
"""

import json
import os
import pathlib
import sys
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
APP = ROOT / "apps/macos/Desire"
CATALOG = APP / "Localizable.xcstrings"
CJK = re.compile(r"[\u3400-\u9fff]")
PLACEHOLDER = re.compile(r"%(?:\d+\$)?[@dfs]|%lld|%ld|%lu|%\.\d+f")
LITERAL_CONTEXT = re.compile(
    r'(?:Text|Button|Label|LabeledContent|Toggle|Picker|Section|Menu)\('
    r'\s*"((?:[^"\\]|\\.)*)"')
MODIFIER_CONTEXT = re.compile(
    r'\.(?:help|accessibilityLabel|accessibilityHint|navigationTitle)\('
    r'\s*"((?:[^"\\]|\\.)*)"')
LOCALIZED_STRING = re.compile(r'String\(localized:\s*"((?:[^"\\]|\\.)*)"')
SWIFT_ESCAPE = re.compile(r"\\(.)")


def escape(key: str) -> str:
    return key.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def unescape_swift(text: str) -> str:
    def replace(match):
        ch = match.group(1)
        return {"n": "\n", "t": "\t", '"': '"', "'": "'", "\\": "\\"}.get(ch, ch)
    return SWIFT_ESCAPE.sub(replace, text)


def placeholder_pattern(key: str):
    parts = []
    last = 0
    for match in PLACEHOLDER.finditer(key):
        parts.append(re.escape(key[last:match.start()]))
        parts.append(r"\\\([^)]*\)")
        last = match.end()
    parts.append(re.escape(key[last:]))
    return re.compile("".join(parts))


def main() -> int:
    catalog = json.loads(CATALOG.read_text(encoding="utf-8"))
    strings = catalog["strings"]
    blob = "\n".join(p.read_text(encoding="utf-8", errors="replace")
                     for p in APP.rglob("*.swift"))

    def referenced(key: str) -> bool:
        literal = ('"' + escape(key) + '"') in blob
        if PLACEHOLDER.search(key):
            # 两种用法：插值键（"%lld x" ↔ "\(n) x"）或 String(format:) 的格式串
            # 字面量（"Expires in %d s"）——后者按逐字引用算。
            return literal or placeholder_pattern(key).search(blob) is not None
        return literal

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

    def looks_like_copy(key: str) -> bool:
        if "\\(" in key or key in strings:
            return False
        if "://" in key or key.startswith("/"):
            return False
        if re.match(r"^\d+(?:\.\d+)? ?(?:MB|KB)/s$", key):
            return False
        if re.match(r"^[a-z0-9_]+(?:\.[a-z0-9_]+)+$", key):
            return False
        if len(key) < 2 or not re.search(r"[A-Za-z\u3400-\u9fff]", key):
            return False
        if CJK.search(key):
            return True
        return " " in key and len(key) >= 4

    allowlist_path = ROOT / "tests/localization-allowlist.txt"
    allowlist = set()
    if allowlist_path.exists():
        for line in allowlist_path.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if line and not line.startswith("#"):
                allowlist.add(line)

    missing_literals = set()
    for pattern in (LITERAL_CONTEXT, MODIFIER_CONTEXT, LOCALIZED_STRING):
        for match in pattern.finditer(blob):
            raw = match.group(1)
            if "\\(" in raw:
                continue
            key = unescape_swift(raw)
            if key in allowlist or key in strings:
                continue
            if looks_like_copy(key):
                missing_literals.add(key)
    missing_literals = sorted(missing_literals)

    # 自检（v0.9.22 ⑧-2）：同一条正则/分类必须能认出"新界面字面量没进目录"。
    if "--self-test" in sys.argv:
        probe = "Localization self-test probe"
        hits = [m.group(1) for m in LITERAL_CONTEXT.finditer(f'Text("{probe}")')]
        assert hits == [probe] and looks_like_copy(probe), "self-test: literal probe not detected"
        print("本地化闸门自检：探针键能被识别")

    dead_stale = [key for key, entry in strings.items()
                  if entry.get("extractionState") == "stale" and not referenced(key)]

    if missing or missing_literals or dead_stale:
        print(f"本地化覆盖：{len(missing)} 条缺译文，{len(missing_literals)} 条界面字面量不在目录，"
              f"{len(dead_stale)} 条死 stale 键")
        for key, lang in missing[:20]:
            print(f"  缺 {lang}: {key[:100]!r}")
        limit = None if os.environ.get("LOC_VERBOSE") else 20
        for key in missing_literals[:limit]:
            print(f"  未入目录: {key[:100]!r}")
        for key in dead_stale[:20]:
            print(f"  死键: {key[:100]!r}")
        return 1
    print(f"本地化覆盖：{len(strings)} 个键，引用键（含插值骨架）三语齐全，"
          "界面字面量全部入目录，无死键")
    return 0


if __name__ == "__main__":
    sys.exit(main())
