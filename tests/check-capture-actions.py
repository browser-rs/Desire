#!/usr/bin/env python3
"""截图/贴图命令面的漂移对账（v0.8.91 件 9）：实现 vs 实现，静态检查，不需要跑应用。

`tests/video-pro-actions.py` 守的是 VideoPro 命令表；这里把同一手法扩到三张表——
它们分散在不同文件里，任何一处多出/漏掉都会"编译照样过、用的时候才哑"：

  1. 右键菜单：`PageContextMenuModel` 的条目表 ↔ `title(for:)` ↔ `PageContextMenu.perform`
     - 条目没文案 → 菜单里显示裸 id；
     - 条目没有执行分支 → 点了没反应（动态子菜单除外：工具箱、反向搜索引擎）；
     - 文案/执行分支没有对应条目 → 死代码（改条目表时忘了删）。
  2. 快捷键：`AppCommands` 的 `binding("<id>")` ↔ `ShortcutMapping` 默认表
     - 菜单用了没登记的 id → 设置页里改不了这条快捷键；
     - 登记了却没有任何菜单项用 → 设置页摆着一个改了不生效的假开关。
  3. Agent 工具：
     - `toolDefs` 里每个工具名都得在某处有分发分支（`case "<名字>":` 或回合循环里
       按名拦截的 `== "<名字>"`）——漏了 = 模型调用时才回"未知工具"；
     - `tests/fixtures/tool-names.txt`（harness 的"真实工具名清单"，守分类覆盖率）
       必须等于从源码提取的清单。它曾停在 286 个而实际 305+：分类覆盖率是在一份
       过期名单上算的。

用法：python3 tests/check-capture-actions.py          # 只检查
      python3 tests/check-capture-actions.py --fix    # 把 tool-names.txt 刷成源码现状
"""
import glob
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APP = ROOT / "apps/macos/Desire"


def read(relative):
    return (APP / relative).read_text(encoding="utf-8")


def block(text, start_marker, end_marker):
    """`start_marker` 到其后的第一个 `end_marker` 之间的源码。"""
    start = text.index(start_marker)
    return text[start:text.index(end_marker, start)]


def menu_model():
    text = read("Features/Browsing/PageContextMenuModel.swift")
    literal_ids = set(re.findall(r'\.item\(id: "([a-zA-Z.]+)"', text))
    engines = re.findall(r'\("([a-zA-Z]+)", "https?://', block(text, "static let reverseEngines", "static func entries"))
    dynamic_ids = {f"image.reverse.{engine}" for engine in engines}
    titles = set(re.findall(r'case "([a-zA-Z.]+)":', block(text, "static func title(for", "\n    }\n}")))
    return literal_ids, dynamic_ids, titles


def menu_host():
    text = read("Features/Browsing/PageContextMenu.swift")
    perform = block(text, "private static func perform(id: String, info: Info)", "\n    }\n\n    // MARK: - 动作")
    cases = set(re.findall(r'case "([a-zA-Z.]+)":', perform))
    reverse_prefix = 'id == "image.reverse.\\($0.id)"' in perform
    toolbox_submenu = 'if id == "selection.toolbox"' in text
    return cases, reverse_prefix, toolbox_submenu


def check_menu(failures):
    literal, dynamic, titles = menu_model()
    cases, reverse_prefix, toolbox_submenu = menu_host()
    emitted = literal | dynamic
    # 父条目（只负责展开子菜单，自己不执行）
    parents = {"image.reverseSearch", "image.addToCampaign", "selection.toolbox"}

    missing_title = sorted(emitted - titles)
    if missing_title:
        failures.append(f"右键菜单：条目没有文案（title(for:) 缺 case）：{missing_title}")
    dead_title = sorted(titles - emitted)
    if dead_title:
        failures.append(f"右键菜单：文案没有对应条目（死 case）：{dead_title}")

    unhandled = []
    for name in sorted(emitted - parents):
        if name in cases:
            continue
        if name.startswith("image.reverse.") and reverse_prefix:
            continue
        if name == "selection.toolbox" and toolbox_submenu:
            continue
        unhandled.append(name)
    if unhandled:
        failures.append(f"右键菜单：条目没有执行分支（perform 缺 case）：{unhandled}")
    dead_case = sorted(cases - emitted)
    if dead_case:
        failures.append(f"右键菜单：执行分支没有对应条目（死 case）：{dead_case}")
    if not literal or not cases:
        failures.append("右键菜单：没解析出条目/执行分支——检查正则是否还贴着源码")
    print(f"右键菜单：条目 {len(emitted)}，文案 {len(titles)}，执行分支 {len(cases)}")


def check_shortcuts(failures):
    used = set(re.findall(r'binding\("([A-Za-z0-9_]+)"', read("App/AppCommands.swift")))
    defined = set(re.findall(r'ShortcutMapping\(id: "([A-Za-z0-9_]+)"',
                             read("Features/Settings/ShortcutMapping.swift")))
    if not used or not defined:
        failures.append("快捷键：没解析出 binding/ShortcutMapping——检查正则是否还贴着源码")
    if used - defined:
        failures.append(f"快捷键：菜单用了没登记的 id（设置页改不了）：{sorted(used - defined)}")
    if defined - used:
        failures.append(f"快捷键：登记了但没有菜单项在用（改了不生效的死配置）：{sorted(defined - used)}")
    print(f"快捷键：菜单 binding {len(used)}，登记 {len(defined)}")


def tool_names():
    defs = read("Features/Agent/BrowserToolProvider+Definitions.swift")
    return re.findall(r'name:\s*"([A-Za-z0-9_]+)"\s*,\s*description:', defs)


def check_tools(failures):
    names = tool_names()
    # 分发形态有两种：provider 的 `case "名字":`，以及回合循环里按名拦截的 `== "名字"`
    #（useTools 这类元工具在 AgentSessionStore 里就被接走，到不了 provider）。
    pattern = re.compile(r'case "([A-Za-z0-9_]+)"\s*:|==\s*"([A-Za-z0-9_]+)"')
    dispatched = set()
    for path in glob.glob(str(APP / "Features/Agent/**/*.swift"), recursive=True):
        for pair in pattern.findall(Path(path).read_text(encoding="utf-8")):
            dispatched.add(pair[0] or pair[1])
    duplicates = sorted({name for name in names if names.count(name) > 1})
    if duplicates:
        failures.append(f"工具：toolDefs 里重名：{duplicates}")
    missing = sorted(set(names) - dispatched)
    if missing:
        failures.append(f"工具：toolDefs 里有定义但没有任何分发分支：{missing}")
    # 比 bridge `/agent/tool-catalog` 的 defs 多 1 个是正常的：`useTools` 定义在 toolDefs
    # 数组之外（useToolsDef，按任务精简工具时才注入请求），静态提取一样能读到。
    if len(names) < 200:
        failures.append(f"工具：只解析出 {len(names)} 个定义——正则可能漏了多行写法")
    print(f"工具：toolDefs {len(names)}，全部分发分支 {len(dispatched)}")


def check_tool_names_fixture(failures, fix=False):
    fixture = ROOT / "tests/fixtures/tool-names.txt"
    expected = "\n".join(sorted(set(tool_names()))) + "\n"
    current = fixture.read_text(encoding="utf-8")
    if current == expected:
        print(f"工具名清单：fixture 与 toolDefs 一致（{expected.count(chr(10))} 个）")
        return
    if fix:
        fixture.write_text(expected, encoding="utf-8")
        print(f"工具名清单：已刷新为 toolDefs 现状（{expected.count(chr(10))} 个）")
        return
    added = sorted(set(expected.split()) - set(current.split()))
    removed = sorted(set(current.split()) - set(expected.split()))
    failures.append("工具名清单 tests/fixtures/tool-names.txt 与 toolDefs 不一致"
                    f"（缺 {len(added)}：{added[:8]}{'…' if len(added) > 8 else ''}；"
                    f"多 {len(removed)}：{removed[:8]}）——跑 python3 tests/check-capture-actions.py --fix")


def main() -> int:
    failures = []
    check_menu(failures)
    check_shortcuts(failures)
    check_tools(failures)
    check_tool_names_fixture(failures, fix="--fix" in sys.argv[1:])
    if failures:
        for line in failures:
            print("FAIL", line)
        return 1
    print("PASS 截图/贴图命令面与工具面一致")
    return 0


if __name__ == "__main__":
    sys.exit(main())
