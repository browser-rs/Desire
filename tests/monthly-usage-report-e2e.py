#!/usr/bin/env python3
"""A-17 月度用量/成本报告与导出核验 E2E（v0.9.47）。

封闭实例：/agent/usage-report 月份形状与 current month，invalid-month，
导出 3 文件/0600/不覆盖，verify 通过/篡改失败/额外文件失败，快照 agentmonthlyreport。
"""
import json
import os
import pathlib
import shutil
import stat
import sys
import tempfile
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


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


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:500]}"), flush=True)


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例")
        return 2
    temp = pathlib.Path(tempfile.mkdtemp(prefix="usage-report-e2e-"))
    try:
        r = call("GET", "/agent/usage-report")
        report = r.get("report") or {}
        ok("A-17 default month report", r.get("ok") is True and report.get("schema") == "desire-usage-report/1"
           and len(report.get("month", "")) == 7 and isinstance(report.get("days"), list)
           and 28 <= len(report.get("days") or []) <= 31, r)
        month = report.get("month") or "2026-12"
        ok("A-17 cost state valid", (report.get("cost") or {}).get("state") in ("known", "partial", "unknown")
           and isinstance(report.get("totals"), dict) and isinstance(report.get("models"), list), report.get("cost"))
        bad = call("GET", "/agent/usage-report?month=2026-13")
        ok("A-17 invalid month", bad.get("ok") is False and bad.get("code") == "invalid-month", bad)
        exp = call("POST", "/agent/usage-report/export", {"month": month, "directory": str(temp)})
        pack = pathlib.Path(exp.get("path") or "")
        ok("A-17 export creates pack", exp.get("ok") is True and pack.is_dir()
           and sorted(p.name for p in pack.iterdir()) == ["manifest.json", "report.csv", "report.json"], exp)
        if pack.is_dir():
            modes = {p.name: stat.S_IMODE(p.stat().st_mode) for p in pack.iterdir()}
            ok("A-17 exported files 0600", all(m == 0o600 for m in modes.values()), modes)
            again = call("POST", "/agent/usage-report/export", {"month": month, "directory": str(temp)})
            ok("A-17 output-exists", again.get("ok") is False and again.get("code") == "output-exists", again)
            verified = call("POST", "/agent/usage-report/verify", {"path": str(pack)})
            ok("A-17 verify valid", verified.get("ok") is True and verified.get("valid") is True
               and verified.get("month") == month, verified)
            # tamper report.json -> sha mismatch, then restore and add extra file
            saved = (pack / "report.json").read_bytes()
            (pack / "report.json").write_bytes(saved + b" ")
            tampered = call("POST", "/agent/usage-report/verify", {"path": str(pack)})
            ok("A-17 verify tampered invalid", tampered.get("ok") is True and tampered.get("valid") is False
               and any("sha-mismatch" in e or "bytes-mismatch" in e for e in tampered.get("errors") or []), tampered)
            (pack / "report.json").write_bytes(saved)
            (pack / "extra.txt").write_text("x")
            extra = call("POST", "/agent/usage-report/verify", {"path": str(pack)})
            ok("A-17 verify extra file invalid", extra.get("ok") is True and extra.get("valid") is False
               and any("unexpected-file" in e for e in extra.get("errors") or []), extra)
            (pack / "extra.txt").unlink()
        missing = call("POST", "/agent/usage-report/verify", {"path": str(temp / "nope")})
        ok("A-17 verify missing invalid-input", missing.get("ok") is False and missing.get("code") == "invalid-input", missing)
        snap = call("GET", "/panel/snapshot?name=agentmonthlyreport", timeout=60)
        ok("A-17 snapshot", snap.get("path") and snap.get("width", 0) >= 760 and snap.get("height", 0) >= 580 and snap.get("width") == snap.get("height", 0) * 760 // 580
           and pathlib.Path(snap.get("path", "")).is_file(), snap)
        passed = sum(1 for _, cond in checks if cond)
        print(f"\nmonthly-usage-report E2E: {passed}/{len(checks)} passed")
        return 0 if passed == len(checks) else 1
    finally:
        shutil.rmtree(temp, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
