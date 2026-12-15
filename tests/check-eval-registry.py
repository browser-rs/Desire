#!/usr/bin/env python3
"""评估登记表防漂移闸门（v0.8.91 件 7）。

规矩：一个 E 编号"存在"的**唯一判据**是 `tests/agent-eval.py` 的 CASES 里有这一行。
别处（ROADMAP 索引、CHANGELOG、规划稿）写"E-xx 已交付"而 CASES 里没有 = 漂移——
0.8.84 规划的 E41–E44、0.8.88 规划的 E52–E55 就这么在索引里"已交付"了两个版本，
文件里根本没有（2026-12-04 盘点抓到）。

豁免——只能写在本文件的三个表里，并且必须带出处：
  COVERED  主题已由别的套件在桥级覆盖（不重复写 agent-eval）
  UNUSED   规划过但从未定义的编号
  PLANNED  本版已规划、还没写完的编号（版本内过渡用）： tolerated 但醒目提示，
           **发版前必须清零**——用例一写完就会因"已在 CASES"被要求删掉这一行

检查项（任一失败即非零退出；接入 tests/run.sh）：
  1. CASES 里的编号不重复
  2. 1…最大编号之间的每个空洞都在豁免表里（删除/改名必须同步登记）
  3. 豁免表里的编号不得同时出现在 CASES 里（补写了就把豁免删掉）
  4. ROADMAP.md 各「近期版本索引」表里出现的 E 编号（含 E41–E44 这种区间写法）
     必须在 CASES 或豁免表里

用法：python3 tests/check-eval-registry.py
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EVAL = os.path.join(ROOT, "tests", "agent-eval.py")
ROADMAP = os.path.join(ROOT, "docs", "ROADMAP.md")

# 主题已由别的套件覆盖：编号 → 出处
COVERED = {
    42: "tests/perf-probe.py（大页面管道：主框架计数落地且不被 iframe 覆盖）",
    43: "tests/perf-probe.py（导航守卫：带监听器走探针 / 无监听器零 JS 双向计数）",
    45: "tests/imagepro-e2e.py（agent 节「E45 闭环」：look/选区/调整图层/compare）",
    46: "tests/imagepro-e2e.py（color 节：色彩不降级）",
}

# 本版已规划、尚未写完的编号（发版前清零）
PLANNED = {
}

# 规划过但从未定义的编号
UNUSED = {
    32: "未使用编号（0.8.57–0.8.69 之间跳过）",
    33: "未使用编号（0.8.57–0.8.69 之间跳过）",
    85: "未使用编号（v0.9.22 规划里没有 85）",
    86: "v0.9.22 ②-1 三态权限并入 E83 + agent-tool-toggle E2E，不单独建编号",
    88: "未使用编号（v0.9.23 规划从 E89 起）",
    90: "v0.9.23 可选 E90 未写（会话 JSON 由桥 E2E 覆盖）；v0.9.24/v0.9.25 ⑧-1 维持豁免",
    91: "v0.9.23 可选 E91 未写（任务 DAG 由桥 E2E 覆盖）；v0.9.24/v0.9.25 ⑧-1 维持豁免",
}


def case_numbers(source):
    """CASES = [ … ] 字面量里出现的 E 编号（按出现顺序）。"""
    start = source.index("\nCASES = [")
    depth = 0
    end = len(source)
    for i in range(start, len(source)):
        if source[i] == "[":
            depth += 1
        elif source[i] == "]":
            depth -= 1
            if depth == 0:
                end = i + 1
                break
    block = source[start:end]
    return [int(n) for n in re.findall(r'\("E(\d+)\b', block)]


def roadmap_numbers(text):
    """各「近期版本索引」小节的表格行里出现的 E 编号；`E41–E44` 这种区间展开成逐个。"""
    numbers = set()
    in_index = False
    for line in text.split("\n"):
        if line.startswith("## "):
            in_index = "近期版本索引" in line
            continue
        if not in_index or not line.startswith("|"):
            continue
        for a, b in re.findall(r"E(\d+)\s*[–-]\s*E?(\d+)", line):
            if int(a) <= int(b) <= int(a) + 40:
                numbers.update(range(int(a), int(b) + 1))
        stripped = re.sub(r"E(\d+)\s*[–-]\s*E?(\d+)", "", line)
        numbers.update(int(n) for n in re.findall(r"E(\d+)\b", stripped))
    return numbers


def main():
    problems = []
    with open(EVAL, encoding="utf-8") as handle:
        cases = case_numbers(handle.read())
    with open(ROADMAP, encoding="utf-8") as handle:
        roadmap = roadmap_numbers(handle.read())

    registered = set(cases)
    duplicates = sorted({n for n in cases if cases.count(n) > 1})
    if duplicates:
        problems.append(f"CASES 里编号重复：{duplicates}")

    holes = sorted(set(range(1, max(registered) + 1)) - registered)
    unexplained = [n for n in holes if n not in COVERED and n not in UNUSED and n not in PLANNED]
    if unexplained:
        problems.append(f"CASES 之外的编号没有登记豁免（加进 COVERED/UNUSED/PLANNED 或补写用例）：{unexplained}")

    overlapping = sorted((set(COVERED) | set(UNUSED) | set(PLANNED)) & registered)
    if overlapping:
        problems.append(f"已在 CASES 里的编号不该留在豁免表（删掉豁免）：{overlapping}")
    both = sorted((set(COVERED) & set(UNUSED)) | (set(COVERED) & set(PLANNED)) | (set(UNUSED) & set(PLANNED)))
    if both:
        problems.append(f"同一个编号登记在两张豁免表里：{both}")
    pending = sorted(set(PLANNED) - registered)
    if pending:
        print(f"⚠ 仍有 {len(pending)} 个编号只在 PLANNED 里（发版前必须写成用例）：{pending}")

    known = registered | set(COVERED) | set(UNUSED) | set(PLANNED)
    dangling = sorted(roadmap - known)
    if dangling:
        problems.append(f"ROADMAP 索引提到但 CASES/豁免表里都没有的编号：{dangling}")

    print(f"评估登记表：CASES {len(registered)} 项"
          f"（E1–E{max(registered)}，空洞 {len(holes)} 个均已登记豁免），"
          f"ROADMAP 索引引用 {len(roadmap)} 个编号，问题 {len(problems)} 个")
    for problem in problems:
        print("  - " + problem)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
