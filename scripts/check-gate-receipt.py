#!/usr/bin/env python3
"""校验发版闸门回执（v0.9.20 H7；2026-12-13 按用户决定收窄）。

`scripts/release-gates.sh` 产出的 `tests/.release-gates-<版本>.json` 必须：
  • 版本号与本次发布一致；
  • releaseBuild / smoke 全部 passed——这两项是每个新二进制都要重新证明的发布产物
    检查，也是仅有的**每版必跑**闸门（全自动，不需要人点授权或守在窗口前）；
  • harness / 190 / agentEval / perf 是按需闸门（--only 点名才跑）：skipped 不拦；
    既然跑了，failed 就不能发版；not_run 必须带原因（会打印出来，照抄进发版记录）。
    发版只测"这一版改过的东西"——未修改功能的套件不每版重跑，功能项落地时的定向
    检查记在规划稿里即算数；harness 由 release.sh 自己跑；
  • 回执提交之后到 HEAD 之间没有影响被测二进制的改动——防止"跑完闸门又继续改代码"。
    允许：文档/CHANGELOG/website/AGENTS.md/回执文件本身、tests/、scripts/、.github/
    （测试与流程脚本不改变 App 二进制；harness 由 release.sh/云端 preflight 覆盖），
    以及 project.pbxproj 里仅 MARKETING_VERSION / CURRENT_PROJECT_VERSION 的版本号行
    （发版冻结提交只改这两处）。任何 apps/ 或 crates/ 源码改动仍使回执失效。

用法：python3 scripts/check-gate-receipt.py <版本>
退出码：0 = 可发版；1 = 拒绝（原因打印到 stderr）。
"""

import json
import subprocess
import sys

REQUIRED = ("releaseBuild", "smoke")
OPTIONAL = ("harness", "190", "agentEval", "perf")
ALL_GATES = REQUIRED + OPTIONAL
ALLOWED_CHANGES = ("CHANGELOG.md", "docs/", "website/", ".gitignore", "AGENTS.md",
                   "tests/", "scripts/", ".github/")
PBX = "apps/macos/Desire.xcodeproj/project.pbxproj"


def fail(message: str) -> "NoReturn":  # noqa: F821
    print(f"✗ {message}", file=sys.stderr)
    sys.exit(1)


def git(*args: str) -> str:
    return subprocess.run(["git", *args], capture_output=True, text=True, check=True).stdout


def main() -> int:
    if len(sys.argv) != 2:
        print("用法：check-gate-receipt.py <版本>", file=sys.stderr)
        return 2
    version = sys.argv[1].lstrip("v")
    path = f"tests/.release-gates-{version}.json"
    try:
        receipt = json.load(open(path, encoding="utf-8"))
    except FileNotFoundError:
        fail(f"没有闸门回执 {path}——先跑 scripts/release-gates.sh {version}")
    except json.JSONDecodeError as exc:
        fail(f"回执不是合法 JSON：{exc}")

    if receipt.get("version") != version:
        fail(f"回执版本是 {receipt.get('version')!r}，本次发布 {version}")
    commit = receipt.get("commit") or ""
    if not commit:
        fail("回执没有记录 commit")
    if subprocess.run(["git", "merge-base", "--is-ancestor", commit, "HEAD"]).returncode != 0:
        fail(f"回执提交 {commit[:8]} 不是 HEAD 的祖先——回执已过期")

    gates = receipt.get("gates") or {}
    missing = [g for g in ALL_GATES if g not in gates]
    if missing:
        fail(f"回执缺闸门：{', '.join(missing)}")
    for gate in REQUIRED:
        status = (gates[gate] or {}).get("status")
        if status != "passed":
            fail(f"闸门 {gate} 是 {status!r}——必须 passed")
    for gate in OPTIONAL:
        row = gates[gate] or {}
        status = row.get("status")
        if status not in ("passed", "skipped", "not_run"):
            fail(f"按需闸门 {gate} 是 {status!r}——既然跑了，红着就不能发版（skipped / passed / not_run + 原因 才行）")
        if status == "not_run" and not (row.get("reason") or "").strip():
            fail(f"{gate} 记了 not_run 但没写原因")

    changed = [line for line in git("diff", "--name-only", commit, "HEAD").splitlines() if line]
    offenders = []
    for path in changed:
        if path.startswith("tests/.release-gates-"):
            continue
        if any(path.startswith(prefix) for prefix in ALLOWED_CHANGES):
            continue
        if path == PBX:
            # 发版冻结提交只允许改版本号/构建号两行；其它 pbxproj 改动按源码变更处理。
            diff = git("diff", "-U0", commit, "HEAD", "--", path)
            risky = []
            for line in diff.splitlines():
                if line.startswith(("+++", "---", "@@")):
                    continue
                if line.startswith(("+", "-")):
                    body = line[1:].strip()
                    if "MARKETING_VERSION" not in body and "CURRENT_PROJECT_VERSION" not in body:
                        risky.append(line)
            if risky:
                offenders.append(path)
            continue
        offenders.append(path)
    if offenders:
        fail("回执之后有代码/测试/工具变更，闸门结论不覆盖它们：\n  " + "\n  ".join(offenders))

    print("✓ 闸门回执有效：", ", ".join(f"{g}={gates[g].get('status')}" for g in ALL_GATES))
    for gate in ALL_GATES:
        row = gates[gate]
        detail = row.get("detail") or ""
        if row.get("status") == "not_run":
            detail = f"not_run — {row.get('reason')}"
        print(f"  {gate}: {row.get('status')} {detail}".rstrip())
    return 0


if __name__ == "__main__":
    sys.exit(main())
