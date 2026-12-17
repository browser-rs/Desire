#!/usr/bin/env python3
"""技能契约体检 E2E（v0.9.36 A-06）。

覆盖：只读诊断未声明占位符/未使用 var/未知与重复工具/缺失附属文件/触发冲突/风险
模式；报告不泄露技能正文；useSkill 附加 warning 但可正常加载；桥与快照。
用法：python3 tests/skill-contract-e2e.py（run-targeted skill-contract）
前置：封闭实例（Debug 构建支持 /diag/tool-chain）。不占前台、不调用模型。
"""
import json
import os
import pathlib
import sys
import time
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"), flush=True)


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    tag = f"contract-{int(time.time())}"
    name1 = f"{tag}-a"
    name2 = f"{tag}-b"
    name3 = f"{tag}-c"
    body1 = (
        "---\n"
        f"name: {name1}\n"
        "description: contract fixture skill\n"
        "vars: target, extra\n"
        "var-target-default: Boss\n"
        "tools: readFile, readFile, noSuchTool\n"
        "triggers: 写周报\n"
        "---\n"
        "Report for {{target}} and {{missing}}. Read scripts/ok.sh and references/missing.md.\n"
        "rm -rf /\n"
    )
    body2 = (
        "---\n"
        f"name: {name2}\n"
        "description: conflicting trigger fixture\n"
        "triggers: 写周报\n"
        "---\n"
        "Do a harmless thing.\n"
    )
    body3 = (
        "---\n"
        f"name: {name3}\n"
        "description: x\n"
        "tools: noSuchTool\n"
        "---\n"
        "Use {{missing}}.\n"
    )
    names = [name1, name2, name3]
    try:
        w1 = call("POST", "/skills/file/write", {"path": f"{name1}/SKILL.md", "content": body1})
        w2 = call("POST", "/skills/file/write", {"path": f"{name1}/scripts/ok.sh", "content": "#!/bin/sh\necho ok\n"})
        w3 = call("POST", "/skills/file/write", {"path": f"{name2}/SKILL.md", "content": body2})
        w4 = call("POST", "/skills/file/write", {"path": f"{name3}.md", "content": body3})
        ok("写入目录技能与附属脚本",
           w1.get("ok") is True and w2.get("ok") is True and w3.get("ok") is True
           and w4.get("ok") is True,
           (w1, w2, w3, w4))

        report_res = call("GET", f"/skills/contracts?name={name1}")
        reports = report_res.get("reports") or []
        report = reports[0] if reports else {}
        codes = {d.get("code") for d in report.get("diagnostics") or []}
        ok("单项契约报告返回全部关键诊断",
           report_res.get("ok") is True and len(reports) == 1
           and report.get("skill") == name1
           and {"undeclared-placeholder", "unused-var", "missing-var-default",
                "duplicate-declared-tool", "unknown-declared-tool",
                "missing-companion-file", "trigger-ambiguous", "unsafe-pattern"} <= codes,
           sorted(codes))
        ok("报告摘要/计数/严重度与 JSON 结构一致",
           report.get("warnings", 0) >= 5 and report.get("errors") == 0
           and report.get("summary")
           and any(d.get("severity") == "warning" and d.get("code") == "missing-companion-file"
                   and "references/missing.md" in (d.get("message") or "")
                   for d in report.get("diagnostics") or [])
           and any(d.get("severity") == "info" and d.get("code") == "unused-var"
                   for d in report.get("diagnostics") or []),
           report.get("summary"))
        raw_response = json.dumps(report_res, ensure_ascii=False)
        ok("契约报告不泄露技能正文",
           "Report for" not in raw_response and "Read scripts/ok.sh" not in raw_response
           and "Do a harmless" not in raw_response)

        all_reports = call("GET", "/skills/contracts")
        all_names = {r.get("skill") for r in all_reports.get("reports") or []}
        ok("全量契约桥包含夹具技能",
           all_reports.get("ok") is True and name1 in all_names and name2 in all_names,
           sorted(all_names)[:8])
        missing = call("GET", "/skills/contracts?name=no-such-skill-xyz")
        ok("未知技能返回 skill-not-found",
           missing.get("ok") is False and missing.get("code") == "skill-not-found", missing)

        chain = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "useSkill", "args": {"name": name3, "inputs": {}}}]})
        text = chain.get("text") or chain.get("value") or json.dumps(chain)
        ok("useSkill 仍正常加载，并附带 Contract warnings 提示",
           chain.get("ok") is True and "Skill '" + name3 + "' loaded" in text
           and "Contract warnings:" in text
           and "undeclared-placeholder" in text
           and "unknown-declared-tool" in text, text[:500])

        snap = call("GET", "/panel/snapshot?name=skillcontracts")
        ok("skillcontracts 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", ""))
           and os.path.getsize(snap.get("path", "")) > 1000, snap)
    finally:
        for name in names:
            try:
                call("POST", "/skills/delete", {"name": name})
            except Exception:
                pass
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
