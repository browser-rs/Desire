#!/usr/bin/env python3
"""Sheet 统一外框巡检（v0.9.47 U-01A）。

新增 `*Sheet` 必须使用 `DesireSheetScaffold`，或在基线里显式登记为待迁移旧
Sheet；已迁移的基线条目必须从基线删除，保证基线只减不增。只做静态、无上下文
猜测：识别「定义名为 *Sheet 的 struct」的 Swift 文件，忽略注释里的引用。
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
APP = ROOT / "apps/macos/Desire"
BASELINE = ROOT / "tests/sheet-migration-baseline.txt"
SHEET_DEF = re.compile(r"\bstruct\s+[A-Za-z0-9_]+Sheet\b")


def strip_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.DOTALL)
    return re.sub(r"//[^\n]*", "", text)


def scan_texts(texts: dict[str, str]):
    """返回 (sheet_files, scaffold_files) 均为相对路径集合。"""
    sheets: set[str] = set()
    scaffolded: set[str] = set()
    for rel, raw in texts.items():
        code = strip_comments(raw)
        if SHEET_DEF.search(code):
            sheets.add(rel)
            if "DesireSheetScaffold" in code:
                scaffolded.add(rel)
    return sheets, scaffolded


def scan_repo():
    texts: dict[str, str] = {}
    for path in sorted(APP.rglob("*.swift")):
        texts[path.relative_to(APP).as_posix()] = path.read_text(
            encoding="utf-8", errors="replace")
    return scan_texts(texts)


def load_baseline() -> set[str]:
    entries: set[str] = set()
    for raw in BASELINE.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        entries.add(line)
    return entries


def self_test() -> int:
    texts = {
        "Features/A/OldSheet.swift": "import SwiftUI\nstruct OldSheet: View { var body: some View { EmptyView() } }\n",
        "Features/A/NewSheet.swift": "import SwiftUI\nstruct NewSheet: View { var body: some View { DesireSheetScaffold(icon: \"x\", title: \"t\", actions: {}, content: {}, footer: {}) } }\n",
        "Features/A/Scaffold.swift": "import SwiftUI\nstruct DesireSheetScaffold<C: View>: View { var body: some View { EmptyView() } }\n",
        "Features/A/CommentOnly.swift": "// struct FakeSheet\nstruct Helper: View { var body: some View { EmptyView() } }\n",
        "Features/A/Model.swift": "struct Sheet { var rows: [[String]] }\n",
    }
    sheets, scaffolded = scan_texts(texts)
    assert sheets == {"Features/A/OldSheet.swift", "Features/A/NewSheet.swift"}, sheets
    assert scaffolded == {"Features/A/NewSheet.swift"}, scaffolded
    print("check-sheet-scaffold self-test: ok")
    return 0


def main() -> int:
    if "--self-test" in sys.argv:
        return self_test()
    if "--generate-baseline" in sys.argv:
        sheets, scaffolded = scan_repo()
        baseline = sorted(sheets - scaffolded)
        BASELINE.write_text(
            "# 旧 Sheet 待迁移基线（v0.9.47 U-01A 生成）\n"
            "# 规则：新增 *Sheet 必须用 DesireSheetScaffold；迁移完成必须从此文件删除对应行。\n"
            + "\n".join(baseline) + "\n",
            encoding="utf-8")
        print(f"wrote baseline: {len(baseline)} legacy sheet files")
        return 0
    if not BASELINE.exists():
        print(f"missing baseline: {BASELINE}")
        return 1
    sheets, scaffolded = scan_repo()
    baseline = load_baseline()
    legacy = sheets - scaffolded
    errors: list[str] = []
    for rel in sorted(legacy - baseline):
        errors.append(f"new sheet without DesireSheetScaffold (not in baseline): {rel}")
    for rel in sorted(baseline - sheets):
        errors.append(f"stale baseline entry (no *Sheet definition / file gone): {rel}")
    for rel in sorted(baseline & scaffolded):
        errors.append(f"stale baseline entry (already migrated to DesireSheetScaffold): {rel}")
    if errors:
        print(f"Sheet 巡检：{len(errors)} 处违规")
        for error in errors:
            print(f"  - {error}")
        return 1
    print(f"Sheet 巡检：{len(sheets)} 个 *Sheet 文件，{len(scaffolded)} 个已用 Scaffold，"
          f"{len(baseline)} 个旧 Sheet 在基线")
    return 0


if __name__ == "__main__":
    sys.exit(main())
