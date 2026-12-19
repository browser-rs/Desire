#!/usr/bin/env python3
"""审批历史审计包导出与只读核验 E2E（v0.9.43 A-14）。

封闭实例（--data-dir）：先尝试经 /approvals/simulate + /approvals/resolve 产生真实
审批记录（无 live session 时明确提示并继续用封闭数据目录种子历史）；随后验证
/approvals/history/audit/preview 过滤/统计/周期校验、export 三文件原子包与脱敏
哨兵、verify 正常/篡改/缺文件/坏 JSON/坏 schema/forbidden key/extra warning、输出
冲突/父目录 symlink/失败清理、只读零修改，最后拍 approvalhistoryaudit 离屏快照。
不联网、不触用户数据。用法：python3 tests/approval-history-audit-e2e.py
"""
import hashlib
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.parse
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import dev_bundle, wait_bridge  # noqa: E402
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
REF_EPOCH = 978307200.0
REDACTION = "no-raw-decision-no-args-no-hook-text"
SCHEMA = "approval-history-audit/1"
MANIFEST_SCHEMA = "approval-history-audit-pack/1"
SOURCE_WHITELIST = {
    "ui", "bridge", "policy", "hook", "injection_guard",
    "agent", "remote", "simulation", "other",
}
FORBIDDEN_KEYS = {
    "decision", "arguments", "args", "result", "response",
    "prompt", "hookreason", "toolargs",
}
SENTINELS = [
    "A14-HOOK-SENTINEL",
    "A14-HOOK-ALLOW-SENTINEL",
    "A14-GUARD-SENTINEL",
    "A14-SOURCE-SENTINEL",
    "A14-MODE-SENTINEL",
    "A14-ARGS-SENTINEL",
    "A14-RESULT-SENTINEL",
    "A14-PROMPT-SENTINEL",
    "A14-RAW-DECISION-SENTINEL",
]


def wait_until(fn, timeout=6.0, interval=0.1):
    end = time.time() + timeout
    last = None
    while time.time() < end:
        last = fn()
        if last:
            return last
        time.sleep(interval)
    return last


def history_rows():
    return call("GET", "/approvals/history?count=200").get("history") or []


def history_tools():
    return {row.get("tool") for row in history_rows()}


def make_seed_entry(entry_id, tool, decision, source, created_unix, host=None,
                    explanation=None):
    row = {
        "id": entry_id,
        "toolName": tool,
        "decision": decision,
        "source": source,
        "createdAt": created_unix - REF_EPOCH,
    }
    if host is not None:
        row["host"] = host
    if explanation is not None:
        row["explanation"] = explanation
    return row


def seed_and_restart(data_dir, seeded, required_tools):
    storage = pathlib.Path(data_dir) / "storage"
    storage.mkdir(parents=True, exist_ok=True)
    history_path = storage / "approval-policy-history.json"

    def write_seed():
        existing = []
        if history_path.exists():
            try:
                loaded = json.loads(history_path.read_text(encoding="utf-8"))
                if isinstance(loaded, list):
                    existing = loaded
            except Exception:
                existing = []
        existing_ids = {item.get("id") for item in existing if isinstance(item, dict)}
        merged = list(seeded) + [item for item in existing
                                 if isinstance(item, dict)
                                 and item.get("id") not in {s["id"] for s in seeded}]
        history_path.write_text(json.dumps(merged), encoding="utf-8")

    def restart():
        result = subprocess.run(
            ["bash", str(ROOT / "tools/launch-hermetic.sh"), data_dir,
             "--app", dev_bundle()],
            cwd=ROOT, capture_output=True, text=True, timeout=90)
        return result.returncode == 0 and wait_bridge(20) is not None, result

    write_seed()
    ok_restart, result = restart()
    if not ok_restart:
        return False, result
    if required_tools.issubset(history_tools()):
        return True, result
    # 上一次实例退出时可能把旧内存历史 flush 覆盖了种子文件；实例稳定后重写再重启一次。
    write_seed()
    ok_restart, result = restart()
    return ok_restart and required_tools.issubset(history_tools()), result


def file_sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def rewrite_manifest_digest(folder, *names):
    manifest_path = folder / "manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    for item in manifest.get("files", []):
        if item.get("path") in names:
            data = (folder / item["path"]).read_bytes()
            item["bytes"] = len(data)
            item["sha256"] = hashlib.sha256(data).hexdigest()
    manifest_path.write_text(
        json.dumps(manifest, sort_keys=True, separators=(",", ":")), encoding="utf-8")


def dir_snapshot(folder):
    out = {}
    for path in sorted(folder.iterdir()):
        out[path.name] = (path.stat().st_mtime_ns, file_sha(path))
    return out


def scan_forbidden_keys(value, path="", found=None):
    if found is None:
        found = []
    if isinstance(value, dict):
        for key, child in value.items():
            child_path = f"{path}.{key}" if path else key
            if key.lower() in FORBIDDEN_KEYS:
                found.append(child_path)
            scan_forbidden_keys(child, child_path, found)
    elif isinstance(value, list):
        for index, child in enumerate(value):
            scan_forbidden_keys(child, f"{path}[{index}]", found)
    return found


def check_codes(payload, code):
    return any(issue.get("code") == code for issue in (payload.get("issues") or []))


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-a14-"))
    tag = uuid.uuid4().hex[:8]
    policy_tools = []
    try:
        now = time.time()
        held_id = str(uuid.uuid4()).upper()
        legacy_id = str(uuid.uuid4()).upper()
        other_id = str(uuid.uuid4()).upper()
        hook_id = str(uuid.uuid4()).upper()
        old_id = str(uuid.uuid4()).upper()
        held_tool = f"e2eAuditSeedHeld-{tag}"
        legacy_tool = f"e2eAuditSeedLegacy-{tag}"
        other_tool = f"e2eAuditSeedOther-{tag}"
        hook_tool = f"e2eAuditSeedHook-{tag}"
        old_tool = f"e2eAuditSeedOld-{tag}"
        seeded = [
            make_seed_entry(
                held_id, held_tool, "held (hook: A14-HOOK-SENTINEL)",
                "Injection Guard", now - 300, host="Example.COM.",
                explanation={
                    "outcome": "needs-confirmation",
                    "reasonCodes": ["injection-taint"],
                    "effectiveMode": "ask", "policyScope": "site",
                    "policyDecision": "allow",
                }),
            make_seed_entry(
                legacy_id, legacy_tool, "denied (site policy: legacy.example.com)",
                "site policy", now - 240, host="legacy.example.com",
                explanation=None),
            make_seed_entry(
                other_id, other_tool,
                "approval required (purchase guard A14-GUARD-SENTINEL)",
                f"A14-SOURCE-SENTINEL unknown-{tag}", now - 180, host=None,
                explanation={
                    "outcome": "needs-confirmation",
                    "reasonCodes": ["purchase-guard"],
                    "effectiveMode": "A14-MODE-SENTINEL",
                    "policyScope": "global", "policyDecision": "deny",
                }),
            make_seed_entry(
                hook_id, hook_tool,
                "allowed (hook note A14-HOOK-ALLOW-SENTINEL)",
                "hook", now - 120, host="hook.example.com",
                explanation={
                    "outcome": "allowed", "reasonCodes": ["full-access"],
                    "effectiveMode": "allow",
                }),
            make_seed_entry(
                old_id, old_tool, "allowed (old policy)", "policy",
                now - 40 * 86400, host="old.example.com",
                explanation={
                    "outcome": "allowed", "reasonCodes": ["global-policy-allow"],
                    "effectiveMode": "allow", "policyScope": "global",
                    "policyDecision": "allow",
                }),
        ]
        required = {held_tool, legacy_tool, other_tool, hook_tool, old_tool}
        seeded_ok, restart = seed_and_restart(data_dir, seeded, required)
        ok("A-14 setup: hermetic restart loads seeded approval history",
           seeded_ok, restart.stderr[-400:] if restart else "")
        if not seeded_ok:
            return finish()
        current = history_rows()
        ok("A-14 setup: seeded records visible via /approvals/history",
           required.issubset({row.get("tool") for row in current}),
           sorted({row.get("tool") for row in current}))

        # ── 真实审批路径（有 live session 时）：simulate + resolve 产生历史 ──
        stale_pending = call("GET", "/agent/approvals")
        if stale_pending.get("pending"):
            call("POST", "/approvals/resolve", {"decision": "deny"})
        allow_tool = f"e2eAuditAllow-{tag}"
        deny_tool = f"e2eAuditDeny-{tag}"
        bridge_tool = f"e2eAuditBridge-{tag}"
        policy_tools.extend([allow_tool, deny_tool, bridge_tool])
        call("POST", "/approvals/policy/mode", {"tool": allow_tool, "mode": "allow"})
        simulate_args = json.dumps({"secret": "A14-ARGS-SENTINEL",
                                    "prompt": "A14-PROMPT-SENTINEL",
                                    "result": "A14-RESULT-SENTINEL"})
        sim = call("POST", "/approvals/simulate",
                   {"tool": allow_tool, "arguments": simulate_args, "risk": "dangerous"})
        allow_row = wait_until(
            lambda: next((row for row in history_rows()
                          if row.get("tool") == allow_tool), None))
        if sim.get("ok") is True and allow_row is not None:
            exp = allow_row.get("explanation") or {}
            ok("A-14 real path: policy allow simulate records allowed + explanation",
               "allowed" in (allow_row.get("decision") or "").lower()
               and allow_row.get("source") == "policy"
               and exp.get("outcome") == "allowed"
               and "global-policy-allow" in (exp.get("reasonCodes") or []),
               (sim, allow_row))

            call("POST", "/approvals/policy/mode", {"tool": deny_tool, "mode": "deny"})
            sim_deny = call("POST", "/approvals/simulate",
                            {"tool": deny_tool, "arguments": simulate_args,
                             "risk": "dangerous"})
            deny_row = wait_until(
                lambda: next((row for row in history_rows()
                              if row.get("tool") == deny_tool), None))
            dexp = (deny_row or {}).get("explanation") or {}
            ok("A-14 real path: policy deny simulate records denied + explanation",
               sim_deny.get("ok") is True and deny_row is not None
               and "denied" in (deny_row.get("decision") or "").lower()
               and deny_row.get("source") == "policy"
               and dexp.get("outcome") == "denied"
               and "global-policy-deny" in (dexp.get("reasonCodes") or []),
               (sim_deny, deny_row))

            call("POST", "/approvals/policy/mode", {"tool": bridge_tool, "mode": "ask"})
            sim_bridge = call("POST", "/approvals/simulate",
                              {"tool": bridge_tool, "arguments": simulate_args,
                               "risk": "dangerous"})
            pending = wait_until(
                lambda: (lambda state: state
                         if state.get("pending") and state.get("tool") == bridge_tool
                         else None)(call("GET", "/agent/approvals")))
            ok("A-14 real path: ask simulate arms pending approval with explanation",
               sim_bridge.get("ok") is True and pending is not None
               and (pending.get("explanation") or {}).get("outcome") == "needs-confirmation",
               (sim_bridge, pending))
            if pending is not None:
                resolved = call("POST", "/approvals/resolve", {"decision": "deny"})
                bridge_row = wait_until(
                    lambda: next((row for row in history_rows()
                                  if row.get("tool") == bridge_tool), None))
                ok("A-14 real path: bridge resolve records decision history",
                   resolved.get("ok") is True and bridge_row is not None
                   and bridge_row.get("source") in ("bridge", "ui")
                   and bridge_row.get("decision") in ("deny", "denied"),
                   (resolved, bridge_row))
        else:
            print("note: /approvals/simulate 未能产生真实审批记录（无 live agent session "
                  "或测试环境限制）；继续用封闭数据目录里已种的确定性历史记录验证审计路径。",
                  sim, flush=True)

        full_from = now - 41 * 86400
        full_to = now + 3600
        empty_from = now - 100000
        empty_to = now - 90000

        def preview(params):
            query = urllib.parse.urlencode(params)
            return call("GET", f"/approvals/history/audit/preview?{query}" if query
                        else "/approvals/history/audit/preview")

        hist_before = call("GET", "/approvals/history?count=200")
        rules_before = call("GET", "/approvals/policy")
        approvals_before = call("GET", "/agent/approvals")

        default_preview = preview({})
        dsum = default_preview.get("summary") or {}
        ok("A-14 preview default: ok/redaction/summary/excludes 40-day-old entry",
           default_preview.get("ok") is True
           and default_preview.get("redaction") == REDACTION
           and default_preview.get("entryCount", 0) >= 4
           and dsum.get("total") == default_preview.get("entryCount")
           and old_tool not in (dsum.get("byTool") or {})
           and (dsum.get("byClass") or {}).get("held", 0) >= 1
           and (dsum.get("bySource") or {}).get("injection_guard", 0) >= 1,
           default_preview)

        held_preview = preview({"tool": held_tool, "from": full_from, "to": full_to})
        hsum = held_preview.get("summary") or {}
        ok("A-14 preview tool filter: source normalized, class/explanation counted",
           held_preview.get("ok") is True and held_preview.get("entryCount") == 1
           and (hsum.get("byClass") or {}).get("held") == 1
           and (hsum.get("byClass") or {}).get("allowed") == 0
           and (hsum.get("bySource") or {}) == {"injection_guard": 1}
           and hsum.get("withExplanation") == 1 and hsum.get("withoutExplanation") == 0,
           held_preview)

        legacy_preview = preview({"tool": legacy_tool, "from": full_from, "to": full_to})
        lsum = legacy_preview.get("summary") or {}
        ok("A-14 preview legacy entry: missing explanation counted, source other",
           legacy_preview.get("ok") is True and legacy_preview.get("entryCount") == 1
           and lsum.get("withoutExplanation") == 1 and lsum.get("withExplanation") == 0
           and (lsum.get("bySource") or {}) == {"other": 1}
           and (lsum.get("byClass") or {}).get("denied") == 1,
           legacy_preview)

        denied_preview = preview({"decisionClass": "denied",
                                  "from": full_from, "to": full_to})
        dclass = (denied_preview.get("summary") or {}).get("byClass") or {}
        ok("A-14 preview decisionClass filter: only denied class counted",
           denied_preview.get("ok") is True
           and denied_preview.get("entryCount", 0) >= 1
           and dclass.get("denied", 0) == denied_preview.get("entryCount")
           and dclass.get("allowed", 0) == 0 and dclass.get("held", 0) == 0
           and dclass.get("other", 0) == 0,
           denied_preview)

        source_preview = preview({"source": "hook", "tool": hook_tool,
                                  "from": full_from, "to": full_to})
        ssum = source_preview.get("summary") or {}
        ok("A-14 preview source filter: only hook source",
           source_preview.get("ok") is True
           and source_preview.get("entryCount") == 1
           and ssum.get("bySource") == {"hook": 1},
           source_preview)

        host_preview = preview({"host": "example.com", "tool": held_tool,
                                "from": full_from, "to": full_to})
        ok("A-14 preview host filter: normalized host matches",
           host_preview.get("ok") is True and host_preview.get("entryCount") == 1,
           host_preview)

        empty_preview = preview({"from": empty_from, "to": empty_to})
        ok("A-14 preview empty period: ok/empty true/zero entries",
           empty_preview.get("ok") is True and empty_preview.get("entryCount") == 0
           and empty_preview.get("empty") is True
           and (empty_preview.get("summary") or {}).get("total") == 0,
           empty_preview)

        bad_period = preview({"from": full_to, "to": full_from})
        ok("A-14 preview reversed period: invalid-period",
           bad_period.get("ok") is False and bad_period.get("code") == "invalid-period",
           bad_period)

        long_period = preview({"from": now - 400 * 86400, "to": now})
        ok("A-14 preview >366 days: invalid-period",
           long_period.get("ok") is False and long_period.get("code") == "invalid-period",
           long_period)

        bad_class = preview({"decisionClass": "bogus"})
        ok("A-14 preview bad decisionClass: invalid-input",
           bad_class.get("ok") is False and bad_class.get("code") == "invalid-input",
           bad_class)

        bad_from = preview({"from": "not-a-number"})
        ok("A-14 preview bad from: invalid-input",
           bad_from.get("ok") is False and bad_from.get("code") == "invalid-input",
           bad_from)

        # ── Export 全量包 ──
        export_parent = work / "export-all"
        export_parent.mkdir()
        exported = call("POST", "/approvals/history/audit/export", {
            "directory": str(export_parent), "from": full_from, "to": full_to})
        folder = pathlib.Path(exported.get("folderPath") or "")
        ok("A-14 export: receipt fields + three file digests",
           exported.get("ok") is True
           and exported.get("entryCount", 0) >= 5
           and exported.get("manifestPath") == str(folder / "manifest.json")
           and len(exported.get("files") or []) == 3
           and (exported.get("summary") or {}).get("total") == exported.get("entryCount"),
           exported)
        ok("A-14 export: ApprovalAudit folder with exactly three files and no temp dirs",
           folder.is_dir() and folder.name.startswith("ApprovalAudit-")
           and sorted(p.name for p in folder.iterdir()) ==
               ["audit.json", "audit.md", "manifest.json"]
           and sorted(p.name for p in export_parent.iterdir()) == [folder.name],
           (folder, list(export_parent.iterdir())))

        audit_obj = json.loads((folder / "audit.json").read_text(encoding="utf-8"))
        manifest_obj = json.loads((folder / "manifest.json").read_text(encoding="utf-8"))
        audit_text = ((folder / "audit.json").read_text(encoding="utf-8")
                      + (folder / "audit.md").read_text(encoding="utf-8")
                      + (folder / "manifest.json").read_text(encoding="utf-8")
                      + json.dumps(exported, ensure_ascii=False))
        entries = audit_obj.get("entries") or []
        by_entry_id = {row.get("entryID"): row for row in entries}
        manifest_digest = manifest_obj.get("entriesSHA256") or ""
        ok("A-14 export: manifest schema/entryCount/entriesSHA present",
           manifest_obj.get("schema") == MANIFEST_SCHEMA
           and manifest_obj.get("generatedAt")
           and manifest_obj.get("entryCount") == len(entries)
           and len(manifest_digest) == 64
           and all(ch in "0123456789abcdef" for ch in manifest_digest),
           manifest_obj)
        file_digests = {row.get("path"): row for row in manifest_obj.get("files") or []}
        digests_ok = (set(file_digests.keys()) == {"audit.json", "audit.md"}
                      and all(file_digests[name].get("bytes") == (folder / name).stat().st_size
                              and file_digests[name].get("sha256") == file_sha(folder / name)
                              for name in ("audit.json", "audit.md")))
        ok("A-14 export: manifest two-file byte/SHA digests match disk",
           digests_ok and bool(manifest_digest),
           (manifest_obj, digests_ok))
        ok("A-14 export: audit schema/redaction/sorted entries/period",
           audit_obj.get("schema") == SCHEMA
           and audit_obj.get("redaction") == REDACTION
           and audit_obj.get("periodStart") and audit_obj.get("periodEnd")
           and [row.get("createdAt") for row in entries] ==
               sorted(row.get("createdAt") for row in entries),
           audit_obj.get("schema"))
        ok("A-14 export: seeded classes/hosts/sources normalized and old entry included",
           by_entry_id.get(held_id, {}).get("decisionClass") == "held"
           and by_entry_id.get(held_id, {}).get("host") == "example.com"
           and by_entry_id.get(held_id, {}).get("source") == "injection_guard"
           and by_entry_id.get(legacy_id, {}).get("decisionClass") == "denied"
           and by_entry_id.get(legacy_id, {}).get("source") == "other"
           and by_entry_id.get(other_id, {}).get("decisionClass") == "held"
           and by_entry_id.get(other_id, {}).get("source") == "other"
           and by_entry_id.get(hook_id, {}).get("decisionClass") == "allowed"
           and by_entry_id.get(old_id, {}).get("decisionClass") == "allowed"
           and all(row.get("source") in SOURCE_WHITELIST for row in entries),
           {key: by_entry_id.get(key) for key in
            [held_id, legacy_id, other_id, hook_id, old_id]})
        held_exp = (by_entry_id.get(held_id) or {}).get("explanation") or {}
        other_exp = (by_entry_id.get(other_id) or {}).get("explanation") or {}
        ok("A-14 export: explanation whitelist kept, legacy missing, bad mode dropped",
           (by_entry_id.get(legacy_id) or {}).get("explanation") is None
           and held_exp.get("outcome") == "needs-confirmation"
           and held_exp.get("reasonCodes") == ["injection-taint"]
           and held_exp.get("effectiveMode") == "ask"
           and held_exp.get("policyScope") == "site"
           and held_exp.get("policyDecision") == "allow"
           and other_exp.get("effectiveMode") is None
           and other_exp.get("policyScope") == "global"
           and other_exp.get("policyDecision") == "deny",
           (held_exp, other_exp))
        forbidden = scan_forbidden_keys(audit_obj)
        ok("A-14 export: no raw decision/args/result/prompt keys or sentinel text",
           not forbidden
           and '"decision":' not in (folder / "audit.json").read_text(encoding="utf-8")
           and all(sentinel not in audit_text for sentinel in SENTINELS),
           (forbidden, [s for s in SENTINELS if s in audit_text]))
        ok("A-14 export: markdown table header and fixed columns, no sentinel",
           "| Time | Tool | Host | Class | Source | Reason codes | Effective mode | Policy scope | Policy decision |"
           in (folder / "audit.md").read_text(encoding="utf-8")
           and all(sentinel not in (folder / "audit.md").read_text(encoding="utf-8")
                   for sentinel in SENTINELS),
           (folder / "audit.md").read_text(encoding="utf-8")[:240])

        # 过滤导出：只含 held 记录。
        filtered_parent = work / "export-filtered"
        filtered_parent.mkdir()
        filtered = call("POST", "/approvals/history/audit/export", {
            "directory": str(filtered_parent), "from": full_from, "to": full_to,
            "tool": held_tool})
        ffolder = pathlib.Path(filtered.get("folderPath") or "")
        fobj = json.loads((ffolder / "audit.json").read_text(encoding="utf-8")) \
            if ffolder.is_dir() else {}
        ok("A-14 export filtered: single tool package only contains that entry",
           filtered.get("ok") is True and filtered.get("entryCount") == 1
           and len(fobj.get("entries") or []) == 1
           and fobj["entries"][0].get("entryID") == held_id,
           filtered)

        # Export 错误路径 / 冲突 / 失败清理。
        empty_dir = work / "export-empty"
        empty_dir.mkdir()
        no_history = call("POST", "/approvals/history/audit/export", {
            "directory": str(empty_dir), "from": empty_from, "to": empty_to})
        ok("A-14 export empty period: no-history and zero writes",
           no_history.get("ok") is False and no_history.get("code") == "no-history"
           and list(empty_dir.iterdir()) == [],
           no_history)

        bad_dir = work / "export-bad-period"
        bad_dir.mkdir()
        bad_export = call("POST", "/approvals/history/audit/export", {
            "directory": str(bad_dir), "from": full_to, "to": full_from})
        ok("A-14 export invalid period: invalid-period and zero writes",
           bad_export.get("ok") is False and bad_export.get("code") == "invalid-period"
           and list(bad_dir.iterdir()) == [],
           bad_export)

        missing_parent = call("POST", "/approvals/history/audit/export", {
            "directory": str(work / "does-not-exist"),
            "from": full_from, "to": full_to})
        ok("A-14 export missing parent: invalid-input",
           missing_parent.get("ok") is False
           and missing_parent.get("code") == "invalid-input",
           missing_parent)

        link_target = work / "symlink-target"
        link_target.mkdir()
        link_path = work / "symlink-parent"
        os.symlink(str(link_target), str(link_path))
        symlink_export = call("POST", "/approvals/history/audit/export", {
            "directory": str(link_path), "from": full_from, "to": full_to})
        ok("A-14 export symlink parent: invalid-input and zero writes",
           symlink_export.get("ok") is False
           and symlink_export.get("code") == "invalid-input"
           and list(link_target.iterdir()) == [],
           symlink_export)

        conflict_dir = work / "export-conflict"
        conflict_dir.mkdir()
        for offset in range(-1, 4):
            stamp = time.strftime("%Y%m%d-%H%M%S", time.gmtime(time.time() + offset))
            (conflict_dir / f"ApprovalAudit-{stamp}").mkdir(exist_ok=True)
        before_conflict = sorted(p.name for p in conflict_dir.iterdir())
        conflict = call("POST", "/approvals/history/audit/export", {
            "directory": str(conflict_dir), "from": full_from, "to": full_to})
        ok("A-14 export existing output: output-exists, no temp dirs/files changed",
           conflict.get("ok") is False and conflict.get("code") == "output-exists"
           and sorted(p.name for p in conflict_dir.iterdir()) == before_conflict
           and not any(p.name.startswith(".") for p in conflict_dir.iterdir()),
           conflict)

        readonly_parent = work / "export-readonly"
        readonly_parent.mkdir()
        os.chmod(readonly_parent, 0o500)
        try:
            readonly_res = call("POST", "/approvals/history/audit/export", {
                "directory": str(readonly_parent), "from": full_from, "to": full_to})
        finally:
            os.chmod(readonly_parent, 0o700)
        ok("A-14 export write failure: rejected and temporary directory cleaned",
           readonly_res.get("ok") is False
           and readonly_res.get("code") == "write-failed"
           and list(readonly_parent.iterdir()) == [],
           readonly_res)

        # ── Verify 正常 / 篡改 / 缺失 / 坏 JSON / schema / forbidden / 计数 ──
        snapshot_before = dir_snapshot(folder)
        verified = call("POST", "/approvals/history/audit/verify", {"path": str(folder)})
        ok("A-14 verify good pack: ok, entryCount/summary/digest, no issues/warnings",
           verified.get("ok") is True
           and verified.get("entryCount") == len(entries)
           and verified.get("entriesSHA256") == manifest_obj.get("entriesSHA256")
           and verified.get("warnings") == 0
           and (verified.get("issues") or []) == []
           and (verified.get("summary") or {}).get("total") == len(entries),
           verified)
        ok("A-14 verify read-only: pack files unchanged",
           dir_snapshot(folder) == snapshot_before)

        def copy_pack(name):
            target = work / name
            shutil.copytree(folder, target)
            return target

        extra_dir = copy_pack("verify-extra")
        (extra_dir / "note.txt").write_text("extra", encoding="utf-8")
        extra = call("POST", "/approvals/history/audit/verify", {"path": str(extra_dir)})
        ok("A-14 verify extra file: ok with warning only",
           extra.get("ok") is True and extra.get("warnings") == 1
           and check_codes(extra, "extra-files")
           and any(issue.get("severity") == "warning"
                   for issue in (extra.get("issues") or [])),
           extra)

        tamper_dir = copy_pack("verify-tamper-md")
        with open(tamper_dir / "audit.md", "ab") as handle:
            handle.write(b"x")
        tampered = call("POST", "/approvals/history/audit/verify", {"path": str(tamper_dir)})
        ok("A-14 verify tampered markdown: rejected with bytes/sha mismatch",
           tampered.get("ok") is False
           and (check_codes(tampered, "bytes-mismatch")
                or check_codes(tampered, "sha-mismatch")),
           tampered)

        missing_audit_dir = copy_pack("verify-missing-audit")
        (missing_audit_dir / "audit.json").unlink()
        missing_audit = call("POST", "/approvals/history/audit/verify",
                             {"path": str(missing_audit_dir)})
        ok("A-14 verify missing audit.json: rejected missing-file",
           missing_audit.get("ok") is False and check_codes(missing_audit, "missing-file"),
           missing_audit)

        missing_manifest_dir = copy_pack("verify-missing-manifest")
        (missing_manifest_dir / "manifest.json").unlink()
        missing_manifest = call("POST", "/approvals/history/audit/verify",
                                {"path": str(missing_manifest_dir)})
        ok("A-14 verify missing manifest.json: rejected missing-file",
           missing_manifest.get("ok") is False
           and check_codes(missing_manifest, "missing-file"),
           missing_manifest)

        corrupt_dir = copy_pack("verify-corrupt-json")
        (corrupt_dir / "audit.json").write_bytes(b"{not valid json")
        rewrite_manifest_digest(corrupt_dir, "audit.json")
        corrupt = call("POST", "/approvals/history/audit/verify", {"path": str(corrupt_dir)})
        ok("A-14 verify corrupt audit.json: rejected invalid-json",
           corrupt.get("ok") is False and check_codes(corrupt, "invalid-json"),
           corrupt)

        schema_dir = copy_pack("verify-bad-schema")
        obj = json.loads((schema_dir / "audit.json").read_text(encoding="utf-8"))
        obj["schema"] = "approval-history-audit/999"
        (schema_dir / "audit.json").write_text(
            json.dumps(obj, sort_keys=True, separators=(",", ":")), encoding="utf-8")
        rewrite_manifest_digest(schema_dir, "audit.json")
        bad_schema = call("POST", "/approvals/history/audit/verify",
                          {"path": str(schema_dir)})
        ok("A-14 verify unsupported schema: rejected unsupported-schema",
           bad_schema.get("ok") is False and check_codes(bad_schema, "unsupported-schema"),
           bad_schema)

        forbid_dir = copy_pack("verify-forbidden")
        obj = json.loads((forbid_dir / "audit.json").read_text(encoding="utf-8"))
        obj["decision"] = "A14-RAW-DECISION-SENTINEL"
        (forbid_dir / "audit.json").write_text(
            json.dumps(obj, sort_keys=True, separators=(",", ":")), encoding="utf-8")
        rewrite_manifest_digest(forbid_dir, "audit.json")
        forbidden_res = call("POST", "/approvals/history/audit/verify",
                             {"path": str(forbid_dir)})
        ok("A-14 verify forbidden raw decision key: rejected forbidden-field",
           forbidden_res.get("ok") is False
           and check_codes(forbidden_res, "forbidden-field"),
           forbidden_res)

        sha_dir = copy_pack("verify-bad-entries-sha")
        manifest = json.loads((sha_dir / "manifest.json").read_text(encoding="utf-8"))
        manifest["entriesSHA256"] = "0" * 64
        (sha_dir / "manifest.json").write_text(
            json.dumps(manifest, sort_keys=True, separators=(",", ":")), encoding="utf-8")
        bad_sha = call("POST", "/approvals/history/audit/verify", {"path": str(sha_dir)})
        ok("A-14 verify entries digest mismatch: rejected entries-sha-mismatch",
           bad_sha.get("ok") is False and check_codes(bad_sha, "entries-sha-mismatch"),
           bad_sha)

        count_dir = copy_pack("verify-bad-count")
        manifest = json.loads((count_dir / "manifest.json").read_text(encoding="utf-8"))
        manifest["entryCount"] = int(manifest.get("entryCount", 0)) + 1
        (count_dir / "manifest.json").write_text(
            json.dumps(manifest, sort_keys=True, separators=(",", ":")), encoding="utf-8")
        bad_count = call("POST", "/approvals/history/audit/verify", {"path": str(count_dir)})
        ok("A-14 verify manifest count mismatch: rejected count-mismatch",
           bad_count.get("ok") is False and check_codes(bad_count, "count-mismatch"),
           bad_count)

        missing_dir = call("POST", "/approvals/history/audit/verify",
                           {"path": str(work / "no-such-pack")})
        ok("A-14 verify missing directory: rejected missing-file",
           missing_dir.get("ok") is False and check_codes(missing_dir, "missing-file"),
           missing_dir)

        verify_link = call("POST", "/approvals/history/audit/verify",
                           {"path": str(link_path)})
        ok("A-14 verify symlink directory: rejected missing-file",
           verify_link.get("ok") is False and check_codes(verify_link, "missing-file"),
           verify_link)

        hist_after = call("GET", "/approvals/history?count=200")
        rules_after = call("GET", "/approvals/policy")
        approvals_after = call("GET", "/agent/approvals")
        ok("A-14 read-only: history, approval rules and pending approval unchanged",
           hist_after == hist_before and rules_after == rules_before
           and approvals_after == approvals_before,
           (len(hist_after.get("history") or []), len(hist_before.get("history") or [])))

        snap, png = snapshot_ok("approvalhistoryaudit")
        ok("A-14 snapshot approvalhistoryaudit PNG", png, snap)
        return finish()
    finally:
        try:
            pending = call("GET", "/agent/approvals")
            if pending.get("pending") and str(pending.get("tool", "")).startswith("e2eAudit"):
                call("POST", "/approvals/resolve", {"decision": "deny"})
            for tool in policy_tools:
                call("POST", "/approvals/policy/remove", {"tool": tool})
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
