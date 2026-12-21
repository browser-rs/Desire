#!/usr/bin/env python3
"""U-01 Sheet 统一视觉体系 E2E（v0.9.47）。

6 个代表快照（promotion experiment/report、task/workflow history、office preflight、
image export）可重复渲染、尺寸正确；12 个迁移 Sheet 文件保留关键 AX 标识；
静态 check-sheet-scaffold 已覆盖基线。不占前台。
"""
import json
import pathlib
import sys
import urllib.error
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:500]}"), flush=True)


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


SNAPSHOTS = {
    "sheetpromotionexperiment": (560, 430),
    "sheetpromotionreport": (860, 560),
    "sheettaskhistory": (760, 580),
    "sheetworkflowhistory": (700, 560),
    "sheetofficepreflight": (680, 480),
    "sheetimageexport": (760, 580),
}
AX_EXPECT = {
    "Features/Promotion/PromotionReportArchiveSheet.swift": ["promotion.reports.period", "promotion.reports.freeze", "promotion.reports.export"],
    "Features/Promotion/PromotionRunbookSheet.swift": ["ops.runbook.add"],
    "Features/Promotion/PromotionBusinessPackSheet.swift": ["ops.businessPack.close", "ops.businessPack.import.apply"],
    "Features/Agent/TaskConfigHistorySheet.swift": ["task.config.history.close", "task.config.history.restore"],
    "Features/Workflows/WorkflowConfigHistorySheet.swift": ["workflow.config.history.close"],
    "Features/Agent/TriggerDecisionLogSheet.swift": ["tasks.triggerLog.clear"],
    "Features/Agent/TaskRunArchiveSheet.swift": ["task.runs.export.save", "task.runs.cleanup.remove"],
    "Features/Office/OfficePreflightSheet.swift": ["office.preflight.sheet"],
    "Features/Office/OfficeCleanupSheet.swift": ["office.cleanup.close", "office.cleanup.save"],
    "Features/Office/OfficeBackupHistorySheet.swift": ["office.backupHistory.close"],
    "Features/Office/PresentationTextEditorSheet.swift": ["ppt.texteditor.sheet"],
}


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例")
        return 2
    for name, (base_w, base_h) in SNAPSHOTS.items():
        first = call("GET", f"/panel/snapshot?name={name}", timeout=120)
        path = pathlib.Path(first.get("path", ""))
        cond = (first.get("path") and path.is_file() and path.stat().st_size > 1024
                and first.get("width", 0) >= base_w and first.get("height", 0) >= base_h
                and abs(first.get("width", 0) * base_h - first.get("height", 0) * base_w)
                <= max(base_w, base_h))
        ok(f"U-01 快照 {name}", cond, first)
        second = call("GET", f"/panel/snapshot?name={name}", timeout=120)
        ok(f"U-01 {name} 可重复渲染",
           second.get("path") and pathlib.Path(second["path"]).is_file()
           and second.get("width") == first.get("width")
           and second.get("height") == first.get("height"), second)
    app = ROOT / "apps/macos/Desire"
    for rel, tokens in AX_EXPECT.items():
        text = (app / rel).read_text(encoding="utf-8")
        missing = [t for t in tokens if t not in text]
        ok(f"U-01 AX 标识保留 {rel.split('/')[-1]}", not missing
           and "DesireSheetScaffold" in text, missing)
    passed = sum(1 for _, cond in checks if cond)
    print(f"\nsheet-design E2E: {passed}/{len(checks)} passed")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
