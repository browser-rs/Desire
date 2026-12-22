#!/usr/bin/env python3
"""桥路由清单对账（v0.9.8 R3，接进 tests/run.sh）。

静态解析 `AutomationServer.swift`：
- `ep("METHOD","path",…)` 文档端点；`case ("METHOD","path")` 实际 dispatch；
- 文档端点必须恰好对应一个 dispatch（query 只用于文档展示，按 path 归一）；
- 同 method+path 不得重复（文档或 dispatch 任一侧）；
- 未文档化的 dispatch 打印清单，但**不失败**（存量逐步补）；
- 自测：人为重复/缺 dispatch 必须被识别。
"""

import collections
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCE = ROOT / "apps/macos/Desire/App/AutomationServer.swift"
EXTENSION_SOURCES = [
    ROOT / "apps/macos/Desire/App/AutomationServer+V0948.swift",
    ROOT / "apps/macos/Desire/App/AutomationServer+V0949.swift",
    ROOT / "apps/macos/Desire/App/AutomationServer+V0950.swift",
    ROOT / "apps/macos/Desire/App/AutomationServer+WebAppsOrganize.swift",
]
METHODS = "GET|POST|PUT|DELETE|PATCH"


def analyze(source: str):
    texts = [source]
    for path in EXTENSION_SOURCES:
        if path.exists():
            texts.append(path.read_text(encoding="utf-8"))
    docs = []
    cases = []
    for text in texts:
        docs += [(m, p.split("?", 1)[0])
                 for m, p in re.findall(r'\bep\("(' + METHODS + r')",\s*"([^"]+)"', text)]
        cases += [(m, p) for m, p in re.findall(
            r'\bcase\s*\("(' + METHODS + r')",\s*"([^"]+)"\)', text)]
    doc_counts = collections.Counter(docs)
    case_counts = collections.Counter(cases)
    doc_dupes = sorted(k for k, n in doc_counts.items() if n > 1)
    case_dupes = sorted(k for k, n in case_counts.items() if n > 1)
    documented = set(docs)
    dispatched = set(cases)
    missing_dispatch = sorted(documented - dispatched)
    undocumented = sorted(dispatched - documented)
    return {
        "doc_count": len(docs),
        "case_count": len(cases),
        "doc_dupes": doc_dupes,
        "case_dupes": case_dupes,
        "missing_dispatch": missing_dispatch,
        "undocumented": undocumented,
    }


def self_test():
    sample = '''
    ep("GET", "/a", "doc")
    ep("GET", "/a", "doc twice")
    ep("GET", "/never", "no dispatch")
    case ("GET", "/a"):
    case ("GET", "/a"):
    case ("POST", "/b"):
    '''
    r = analyze(sample)
    assert r["doc_dupes"] == [("GET", "/a")], r
    assert r["case_dupes"] == [("GET", "/a")], r
    assert r["missing_dispatch"] == [("GET", "/never")], r
    assert r["undocumented"] == [("POST", "/b")], r
    print("check-routes self-test: ok")


def main() -> int:
    self_test()
    if not SOURCE.exists():
        print(f"missing {SOURCE}")
        return 1
    r = analyze(SOURCE.read_text(encoding="utf-8"))
    print(f"bridge routes: {r['doc_count']} documented, {r['case_count']} dispatch")
    errors = []
    if r["doc_dupes"]:
        errors.append("duplicate documented routes: " + ", ".join(
            f"{m} {p}" for m, p in r["doc_dupes"]))
    if r["case_dupes"]:
        errors.append("duplicate dispatch routes: " + ", ".join(
            f"{m} {p}" for m, p in r["case_dupes"]))
    if r["missing_dispatch"]:
        errors.append("documented routes without dispatch: " + ", ".join(
            f"{m} {p}" for m, p in r["missing_dispatch"]))
    if errors:
        for error in errors:
            print("✗ " + error)
        return 1
    if r["undocumented"]:
        print(f"undocumented dispatch ({len(r['undocumented'])}; non-fatal, add ep() over time):")
        for method, path in r["undocumented"]:
            print(f"  - {method} {path}")
    print("bridge route inventory: ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
