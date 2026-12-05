#!/usr/bin/env python3
"""约定遵从巡检（v0.8.95 件 7）。

AGENTS.md 里的几条"禁止"只写在文档里靠人记，落地时总会漏（v0.8.95 实测：
`Color.accentColor` 3 处、`ForEach(x.indices, id: \\.self)` 8 处）。这里把它们
做成静态检查，进 tests/run.sh——非注释命中即失败，白名单必须写明理由。

只查"代码里出现就一定错"的模式；需要上下文的（runModal、frame(width:) 等）不查。
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
APP = ROOT / "apps/macos/Desire"

# (id, 说明, 正则)
RULES = [
    ("accent", "强调色只能用 .tint 系样式，禁止 Color.accentColor", re.compile(r"Color\.accentColor")),
    ("foreach", "ForEach(x.indices, id: \\.self) 越界形态，用 Array(x.enumerated())",
     re.compile(r"\.indices,\s*id:\s*\\\.self")),
    ("defaults", "UserDefaults.standard 一律走 AppPrefs.defaults", re.compile(r"UserDefaults\.standard")),
    ("menubar", "菜单栏入口用 NSStatusItem（MenuBarExtra 会无限图更新）", re.compile(r"\bMenuBarExtra\b")),
    ("terminate", "退出统一走 AppDelegate.requestTerminate()", re.compile(r"NSApp\.terminate\(")),
    ("kvc", "私有 KVC 键只允许 BrowserWKWebView 的 _inspector 守卫用法", re.compile(r'value\(forKey:\s*"_')),
]

# 文件 → 允许的规则 id（每条都要有理由）
ALLOW = {
    # requestTerminate 自己的实现里要调 NSApp.terminate。
    "App/DesireApp.swift": {"terminate"},
    # 0.3.x 起受 responds(to:) 守卫的 _inspector（见 DEVTOOLS2 决策稿 §5）。
    "Features/Browsing/BrowserWKWebView.swift": {"kvc"},
}


def is_comment(line: str) -> bool:
    stripped = line.lstrip()
    return stripped.startswith("//") or stripped.startswith("*")


def main() -> int:
    violations = []
    files = sorted(APP.rglob("*.swift"))
    for path in files:
        rel = path.relative_to(APP).as_posix()
        allowed = ALLOW.get(rel, set())
        for lineno, line in enumerate(path.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
            if is_comment(line):
                continue
            for rule_id, label, pattern in RULES:
                if rule_id in allowed:
                    continue
                if pattern.search(line):
                    violations.append((rel, lineno, label, line.strip()[:120]))
    if violations:
        print(f"约定巡检：{len(violations)} 处违规")
        for rel, lineno, label, snippet in violations:
            print(f"  {rel}:{lineno}  {label}\n    {snippet}")
        return 1
    print(f"约定巡检：{len(files)} 个文件，零违规")
    return 0


if __name__ == "__main__":
    sys.exit(main())
