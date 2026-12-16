#!/usr/bin/env python3
r"""站点工具策略迁移 E2E（v0.9.30 ②-1）。

桥导出仅 host 规则（无 id/时间/全局/suspendedDecision）；preview 严格 host 与
未知工具分类（新增拒绝默认选、新增 allow/冲突默认不选、allow 必须显式
selectedAllowEntryIDs）；非法选择/摘要不符整批拒绝无部分写；默认/显式 apply
只改 host 规则且全局模式、site-agent requireConfirmation 与 DPP deny 守卫不变；
本机备份 0600 且含 before/after 站点规则全集；stale-plan 无部分写；restore
差异预览：一致 key 默认恢复、迁移后修改为冲突、迁移后新建规则不删；恢复成功
删除备份，删除备份失败回滚并报错；agentpolicytransfer 快照核对风险标识。

前置：封闭实例（run-targeted 起）。不占前台。
用法：python3 tests/agent-policy-transfer-e2e.py（bash tests/run-targeted.sh agent-policy-transfer）
"""
import json
import pathlib
import stat
import sys
import time
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []

SHOP = "shop.policy.e2e.test"
MAIL = "mail.policy.e2e.test"
SAME = "same.policy.e2e.test"
BANK = "bank.policy.e2e.test"
DOCS = "docs.policy.e2e.test"
OTHER = "other.policy.e2e.test"
LATER = "later.policy.e2e.test"


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=90):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def call_raw(method, path, body=None, timeout=90):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            return resp.read().decode()
    except urllib.error.HTTPError as exc:
        return exc.read().decode()


def policy_rows():
    return call("GET", "/approvals/policy").get("rules") or []


def site_map():
    out = {}
    for row in policy_rows():
        if row.get("host"):
            out[(row.get("tool"), row.get("host"))] = row.get("decision")
    return out


def global_row(tool):
    return next((r for r in policy_rows()
                 if r.get("tool") == tool and not r.get("host")), None)


def transfer(body):
    return call("POST", "/approvals/policy/transfer", body, timeout=120)


def site_mode(tool, host, mode):
    return call("POST", "/approvals/policy/site-mode",
                {"tool": tool, "host": host, "mode": mode})


def preview_manifest(manifest=None, content=None, text=None):
    body = {"op": "preview"}
    if manifest is not None:
        body["manifest"] = manifest
    if content is not None:
        body["content"] = content
    if text is not None:
        body["text"] = text
    return transfer(body)


def apply_plan(plan_id, selected, allow=None, digest=None):
    body = {"op": "apply", "planID": plan_id,
            "selectedEntryIDs": selected,
            "selectedAllowEntryIDs": allow or []}
    if digest is not None:
        body["digest"] = digest
    return transfer(body)


def entry(plan, idx):
    return next((e for e in plan.get("entries") or [] if e.get("entryID") == str(idx)), {})


def entry_id(plan, tool, host):
    hit = next((e for e in plan.get("entries") or []
                if e.get("toolName") == tool and e.get("host") == host), None)
    return hit.get("entryID") if hit else None


def site_prefs_snapshot():
    prefs = call("GET", "/site-agent-prefs").get("preferences") or []
    return next((p for p in prefs if p.get("host") == BANK), None)


def dpp_rules_snapshot():
    rules = call("GET", "/dpp/action-approvals").get("rules") or []
    return next((r for r in rules if r.get("host") == BANK and r.get("action") == "submit"), None)


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    data_dir = pathlib.Path(startup["dataDir"])
    backup_dir = data_dir / "ApprovalPolicy"
    backup_path = backup_dir / "last-transfer-backup.json"
    initial_rows = policy_rows()
    initial_site_keys = {(r.get("tool"), r.get("host")) for r in initial_rows if r.get("host")}
    initial_globals = {r.get("tool"): r.get("mode") for r in initial_rows if not r.get("host")}
    initial_site_pref = site_prefs_snapshot()
    initial_dpp_rule = dpp_rules_snapshot()
    created_chmod = False
    try:
        # 前置：已知全局模式 + 两个上层守卫（forceConfirm / DPP deny）。
        call("POST", "/approvals/policy/mode", {"tool": "executeJS", "mode": "allow"})
        call("POST", "/approvals/policy/mode", {"tool": "click", "mode": "deny"})
        ok("前置：全局模式已写入（executeJS allow / click deny）",
           (global_row("executeJS") or {}).get("decision") == "allow"
           and (global_row("click") or {}).get("decision") == "deny")
        call("POST", "/site-agent-prefs", {"host": BANK, "requireConfirmation": True})
        call("POST", "/dpp/action-approvals/deny", {"host": BANK, "action": "submit"})
        pref_before = site_prefs_snapshot()
        dpp_before = dpp_rules_snapshot()
        ok("前置：站点强制确认与 DPP 逐动作拒绝已设置",
           pref_before is not None and pref_before.get("requireConfirmation") is True
           and dpp_before is not None and dpp_before.get("decision") == "deny",
           (pref_before, dpp_before))

        # 初始站点规则。
        site_mode("executeJS", SHOP, "allow")
        site_mode("click", MAIL, "deny")
        site_mode("click", SAME, "allow")
        baseline_map = {("executeJS", SHOP): "allow", ("click", MAIL): "deny",
                        ("click", SAME): "allow"}
        ok("前置：三条站点规则就绪",
           all(site_map().get(k) == v for k, v in baseline_map.items()), site_map())

        # 导出仅 host 规则。
        exported_raw = call_raw("POST", "/approvals/policy/transfer", {"op": "export"})
        exported = json.loads(exported_raw)
        exp_rules = exported.get("rules") or []
        ok("导出 schemaVersion=1 仅 host allow/deny 规则、无 id/时间/全局/suspended 字段",
           exported.get("ok") is True and exported.get("schemaVersion") == 1
           and len(exp_rules) == 3
           and all(set(r.keys()) == {"toolName", "host", "decision"} for r in exp_rules)
           and all(r.get("host") for r in exp_rules)
           and "createdAt" not in exported_raw and "suspendedDecision" not in exported_raw
           and '"id"' not in exported_raw
           and {(r["toolName"], r["host"], r["decision"]) for r in exp_rules}
               == {(t, h, d) for (t, h), d in baseline_map.items()}, exported)

        bad_version = preview_manifest(manifest={"schemaVersion": 2, "rules": []})
        bad_structure = preview_manifest(manifest={"schemaVersion": 1})
        bad_json = preview_manifest(text="not-json")
        too_many = preview_manifest(manifest={
            "schemaVersion": 1,
            "rules": [{"toolName": "click", "host": "a.example", "decision": "deny"}] * 501})
        ok("版本/结构/畸形 JSON/超 500 条整份拒绝并带错误码",
           bad_version.get("ok") is False and bad_version.get("code") == "unsupported-version"
           and bad_structure.get("ok") is False and bad_structure.get("code") == "invalid-structure"
           and bad_json.get("ok") is False and bad_json.get("code") == "invalid-json"
           and too_many.get("ok") is False and too_many.get("code") == "too-many-rules",
           (bad_version, bad_structure, bad_json, too_many))

        manifest = {"schemaVersion": 1, "rules": [
            {"toolName": "executeJS", "host": SHOP, "decision": "deny"},
            {"toolName": "click", "host": MAIL, "decision": "allow"},
            {"toolName": "click", "host": SAME, "decision": "allow"},
            {"toolName": "executeJS", "host": BANK, "decision": "deny"},
            {"toolName": "click", "host": DOCS, "decision": "allow"},
            {"toolName": "madeUpTool", "host": "x.policy.e2e.test", "decision": "deny"},
            {"toolName": "executeJS", "host": "https://bad.example/path", "decision": "deny"},
            {"toolName": "click", "host": DOCS, "decision": "deny"},
            {"toolName": "scroll", "host": "new.policy.e2e.test", "decision": "block"},
        ]}
        rules_before_preview = policy_rows()
        prev = preview_manifest(manifest=manifest)
        ok("预览返回 planID/digest/expiresAt/baseRevision 与分类计数",
           prev.get("ok") is True and bool(prev.get("planID"))
           and len(prev.get("digest") or "") == 16 and prev.get("expiresAt")
           and prev.get("kind") == "transfer" and prev.get("baseRevision") is not None
           and prev.get("new") == 2 and prev.get("conflict") == 2
           and prev.get("unchanged") == 1 and prev.get("unknownTool") == 1
           and prev.get("invalidHost") == 1 and prev.get("invalidOther") == 2
           and prev.get("defaultSelectedIDs") == ["3"], prev)
        ok("预览逐条：冲突收紧/放宽、新增拒绝/允许、未知工具、非法 host、重复、无效决定",
           entry(prev, 0).get("classification") == "conflict"
           and entry(prev, 0).get("before") == "allow" and entry(prev, 0).get("after") == "deny"
           and entry(prev, 0).get("fileDecision") == "deny"
           and entry(prev, 0).get("defaultSelected") is False
           and entry(prev, 0).get("relaxesAllow") is False
           and entry(prev, 1).get("classification") == "conflict"
           and entry(prev, 1).get("before") == "deny" and entry(prev, 1).get("after") == "allow"
           and entry(prev, 1).get("relaxesAllow") is True
           and entry(prev, 2).get("classification") == "unchanged"
           and entry(prev, 2).get("selectable") is False
           and entry(prev, 3).get("classification") == "new"
           and entry(prev, 3).get("defaultSelected") is True
           and entry(prev, 3).get("relaxesAllow") is False
           and entry(prev, 4).get("classification") == "new"
           and entry(prev, 4).get("defaultSelected") is False
           and entry(prev, 4).get("relaxesAllow") is True
           and entry(prev, 5).get("classification") == "unknown-tool"
           and entry(prev, 5).get("code") == "unknown-tool"
           and entry(prev, 6).get("classification") == "invalid-host"
           and entry(prev, 6).get("code") == "invalid-host"
           and entry(prev, 7).get("classification") == "duplicate-rule"
           and entry(prev, 7).get("selectable") is False
           and entry(prev, 8).get("classification") == "invalid-decision",
           prev.get("entries"))
        ok("预览不写规则不写备份文件",
           policy_rows() == rules_before_preview and not backup_path.exists())

        allow_new_bad = apply_plan(prev.get("planID") or "", ["4"], digest=prev.get("digest"))
        allow_conflict_bad = apply_plan(prev.get("planID") or "", ["1"], digest=prev.get("digest"))
        invalid_sel = apply_plan(prev.get("planID") or "", ["5"], digest=prev.get("digest"))
        empty_sel = apply_plan(prev.get("planID") or "", [], digest=prev.get("digest"))
        bad_digest = apply_plan(prev.get("planID") or "", ["3"], digest="deadbeef")
        ok("allow 未显式确认/无效选择/空选择/摘要不符整批拒绝且无部分写",
           allow_new_bad.get("ok") is False and allow_new_bad.get("code") == "allow-not-confirmed"
           and allow_conflict_bad.get("ok") is False
           and allow_conflict_bad.get("code") == "allow-not-confirmed"
           and invalid_sel.get("ok") is False and invalid_sel.get("code") == "invalid-selection"
           and empty_sel.get("ok") is False and empty_sel.get("code") == "no-selection"
           and bad_digest.get("ok") is False and bad_digest.get("code") == "stale-plan"
           and policy_rows() == rules_before_preview and not backup_path.exists(),
           (allow_new_bad, allow_conflict_bad, invalid_sel, empty_sel, bad_digest))

        # 应用默认风格选择：冲突收紧 + 新增拒绝（均无需 allow 确认）。
        applied = apply_plan(prev.get("planID") or "", ["0", "3"], digest=prev.get("digest"))
        after_map = site_map()
        ok("apply 只应用选中 deny 变更并回报 changes/applied",
           applied.get("ok") is True and applied.get("applied") == 2
           and {(c.get("toolName"), c.get("host"), c.get("decision"))
                for c in applied.get("changes") or []}
               == {("executeJS", SHOP, "deny"), ("executeJS", BANK, "deny")}
           and after_map.get(("executeJS", SHOP)) == "deny"
           and after_map.get(("executeJS", BANK)) == "deny"
           and after_map.get(("click", MAIL)) == "deny"
           and after_map.get(("click", DOCS)) is None,
           (applied, after_map))
        ok("全局模式、forceConfirm、DPP deny 守卫均未被导入改变",
           (global_row("executeJS") or {}).get("decision") == "allow"
           and (global_row("click") or {}).get("decision") == "deny"
           and site_prefs_snapshot() == pref_before
           and dpp_rules_snapshot() == dpp_before,
           (site_prefs_snapshot(), dpp_rules_snapshot()))
        ok("导入前写入受限本机备份（0600）含 before/after 站点规则全集、无全局/历史",
           backup_path.is_file()
           and stat.S_IMODE(backup_path.stat().st_mode) == 0o600
           and stat.S_IMODE(backup_dir.stat().st_mode) == 0o700)
        backup = json.loads(backup_path.read_text(encoding="utf-8")) if backup_path.is_file() else {}
        before_rules = backup.get("before") or []
        after_rules = backup.get("after") or []
        ok("备份内容 before/after 均为站点规则全集",
           backup.get("schemaVersion") == 1
           and {(r["toolName"], r["host"], r["decision"]) for r in before_rules}
               == {(t, h, d) for (t, h), d in baseline_map.items()}
           and {(r["toolName"], r["host"], r["decision"]) for r in after_rules}
               == {("click", MAIL, "deny"), ("click", SAME, "allow"),
                   ("executeJS", SHOP, "deny"), ("executeJS", BANK, "deny")}
           and all(r.get("host") for r in before_rules + after_rules)
           and "history" not in backup, backup)

        again = apply_plan(prev.get("planID") or "", ["0"], digest=prev.get("digest"))
        ok("重复 apply 返回 plan-already-applied 且不增殖",
           again.get("ok") is False and again.get("code") == "plan-already-applied"
           and site_map() == after_map, again)

        # 配置变化让旧计划 stale。
        stale_prev = preview_manifest(manifest={"schemaVersion": 1, "rules": [
            {"toolName": "click", "host": "stale.policy.e2e.test", "decision": "deny"},
        ]})
        site_mode("click", OTHER, "allow")
        stale_apply = apply_plan(stale_prev.get("planID") or "", ["0"],
                                 digest=stale_prev.get("digest"))
        ok("预览后规则变化：apply 返回 stale-plan 且无部分写",
           stale_apply.get("ok") is False and stale_apply.get("code") == "stale-plan"
           and site_map().get(("click", "stale.policy.e2e.test")) is None
           and site_map().get(("click", OTHER)) == "allow", stale_apply)

        # 迁移后外部修改：删 shop、mail 改 allow、新建 later（不删）。
        site_mode("executeJS", SHOP, "ask")
        site_mode("click", MAIL, "allow")
        site_mode("click", LATER, "allow")
        restore_prev = transfer({"op": "restore"})
        ok("restore 差异预览：一致 key 默认恢复、改动 key 冲突、未变只读、迁移后新建不出现",
           restore_prev.get("ok") is True and restore_prev.get("kind") == "restore"
           and entry_id(restore_prev, "click", LATER) is None
           and entry_id(restore_prev, "click", OTHER) is None
           and entry(restore_prev, int(entry_id(restore_prev, "executeJS", SHOP)))
               .get("classification") == "restore-conflict"
           and entry(restore_prev, int(entry_id(restore_prev, "executeJS", SHOP)))
               .get("after") == "allow"
           and entry(restore_prev, int(entry_id(restore_prev, "click", MAIL)))
               .get("classification") == "restore-conflict"
           and entry(restore_prev, int(entry_id(restore_prev, "click", MAIL)))
               .get("after") == "deny"
           and entry(restore_prev, int(entry_id(restore_prev, "executeJS", BANK)))
               .get("classification") == "restore"
           and entry(restore_prev, int(entry_id(restore_prev, "executeJS", BANK)))
               .get("defaultSelected") is True
           and entry(restore_prev, int(entry_id(restore_prev, "click", SAME)))
               .get("classification") == "unchanged",
           restore_prev)
        shop_id = entry_id(restore_prev, "executeJS", SHOP)
        mail_id = entry_id(restore_prev, "click", MAIL)
        bank_id = entry_id(restore_prev, "executeJS", BANK)
        restore_no_allow = apply_plan(restore_prev.get("planID") or "",
                                      [shop_id, mail_id, bank_id],
                                      allow=[], digest=restore_prev.get("digest"))
        restore_ok = apply_plan(restore_prev.get("planID") or "",
                                [shop_id, mail_id, bank_id],
                                allow=[shop_id], digest=restore_prev.get("digest"))
        restored_map = site_map()
        ok("restore：放宽 allow 未确认拒绝；确认后一次恢复并把未变冲突留待选择",
           restore_no_allow.get("ok") is False
           and restore_no_allow.get("code") == "allow-not-confirmed"
           and restore_ok.get("ok") is True and restore_ok.get("applied") == 3
           and restored_map.get(("executeJS", SHOP)) == "allow"
           and restored_map.get(("click", MAIL)) == "deny"
           and restored_map.get(("executeJS", BANK)) is None
           and restored_map.get(("click", SAME)) == "allow"
           and restored_map.get(("click", LATER)) == "allow"
           and restored_map.get(("click", OTHER)) == "allow",
           (restore_no_allow, restore_ok, restored_map))
        ok("restore 成功后删除备份且守卫/全局未变",
           not backup_path.exists()
           and (global_row("executeJS") or {}).get("decision") == "allow"
           and (global_row("click") or {}).get("decision") == "deny"
           and site_prefs_snapshot() == pref_before
           and dpp_rules_snapshot() == dpp_before)
        no_backup = transfer({"op": "restore"})
        ok("无备份时 restore 预览返回 no-backup",
           no_backup.get("ok") is False and no_backup.get("code") == "no-backup", no_backup)

        # 显式 allow 的新增导入。
        allow_manifest = {"schemaVersion": 1, "rules": [
            {"toolName": "click", "host": DOCS, "decision": "allow"},
        ]}
        allow_prev = preview_manifest(manifest=allow_manifest)
        allow_default_sel = entry(allow_prev, 0)
        allow_apply = apply_plan(allow_prev.get("planID") or "", ["0"], allow=["0"],
                                 digest=allow_prev.get("digest"))
        ok("新增 allow 默认不选、显式确认后导入且不影响全局/守卫",
           allow_default_sel.get("classification") == "new"
           and allow_default_sel.get("defaultSelected") is False
           and allow_default_sel.get("relaxesAllow") is True
           and allow_apply.get("ok") is True and allow_apply.get("applied") == 1
           and site_map().get(("click", DOCS)) == "allow"
           and (global_row("click") or {}).get("decision") == "deny"
           and site_prefs_snapshot() == pref_before
           and dpp_rules_snapshot() == dpp_before,
           (allow_prev, allow_apply))

        # 备份删除失败：恢复回滚并明确失败，不误报成功。
        restore2_prev = transfer({"op": "restore"})
        docs_id = entry_id(restore2_prev, "click", DOCS)
        backup_dir.chmod(0o555)
        created_chmod = True
        delete_fail = apply_plan(restore2_prev.get("planID") or "", [docs_id],
                                 allow=[], digest=restore2_prev.get("digest"))
        backup_dir.chmod(0o755)
        created_chmod = False
        ok("恢复备份删除失败：返回 backup-delete-failed 并回滚规则、备份仍在",
           restore2_prev.get("ok") is True and docs_id is not None
           and delete_fail.get("ok") is False
           and delete_fail.get("code") == "backup-delete-failed"
           and site_map().get(("click", DOCS)) == "allow"
           and backup_path.exists(), delete_fail)
        restore3_prev = transfer({"op": "restore"})
        docs_id3 = entry_id(restore3_prev, "click", DOCS)
        restore3 = apply_plan(restore3_prev.get("planID") or "", [docs_id3],
                              allow=[], digest=restore3_prev.get("digest"))
        ok("权限恢复后重试恢复成功并删除备份",
           restore3.get("ok") is True and site_map().get(("click", DOCS)) is None
           and not backup_path.exists(), restore3)

        shot = call("GET", "/panel/snapshot?name=agentpolicytransfer", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("agentpolicytransfer 预览离屏快照拍得出来且风险标识计数正确",
           shot_path.is_file() and shot_path.stat().st_size > 1500
           and shot.get("new") == 2 and shot.get("conflict") == 2
           and shot.get("unknownTool") == 1 and shot.get("invalidHost") == 1
           and shot.get("relaxes") == 2, shot)
    finally:
        try:
            backup_dir.chmod(0o755)
        except Exception:
            pass
        # 清理测试站点规则（仅删除本脚本新增、初始不存在的 host 规则）。
        try:
            for row in policy_rows():
                if not row.get("host"):
                    continue
                key = (row.get("tool"), row.get("host"))
                if key not in initial_site_keys:
                    call("POST", "/approvals/policy/remove",
                         {"tool": row.get("tool"), "host": row.get("host")})
        except Exception:
            pass
        try:
            for tool in ("executeJS", "click"):
                if tool in initial_globals:
                    call("POST", "/approvals/policy/mode",
                         {"tool": tool, "mode": initial_globals[tool]})
                else:
                    call("POST", "/approvals/policy/remove", {"tool": tool})
        except Exception:
            pass
        try:
            if initial_site_pref is None:
                call("POST", "/site-agent-prefs/remove", {"host": BANK})
        except Exception:
            pass
        try:
            if initial_dpp_rule is None:
                call("POST", "/dpp/action-approvals/revoke",
                     {"host": BANK, "action": "submit"})
        except Exception:
            pass
    failed = [label for label, good in checks if not good]
    print(f"\n站点工具策略迁移 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
